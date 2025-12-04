# https://github.com/docker-library/buildpack-deps/blob/master/debian/trixie/curl/Dockerfile
# wget, curl
FROM buildpack-deps:trixie-curl
ARG username
# WORKDIR /root

# Python from Source
# https://github.com/docker-library/python/blob/master/3.14/trixie/Dockerfile
ENV PYTHON_VERSION 3.14.0
# https://serverfault.com/questions/618994/when-building-from-dockerfile-debian-ubuntu-package-install-debconf-noninteract
# environment variable persists after the build, e.g. when you run docker exec -it ... bash
# debconf: unable to initialize frontend error
# ENV DEBIAN_FRONTEND noninteractive
ARG DEBIAN_FRONTEND=noninteractive

RUN set -eux; \
	\
	[ -z "${username}" ] && echo "ERROR: username build argument is required!" && exit 1; \
	\
	apt-get update; \
	apt-get install -y --no-install-recommends \
		xz-utils \
	; \
	apt-get dist-clean ; \
	\
	wget -O python.tar.xz "https://www.python.org/ftp/python/${PYTHON_VERSION%%[a-z]*}/Python-$PYTHON_VERSION.tar.xz"; \
	mkdir -p /usr/src/python; \
	tar --extract --directory /usr/src/python --strip-components=1 --file python.tar.xz; \
	rm python.tar.xz

# https://devguide.python.org/contrib/workflows/install-dependencies/
RUN set -eux; \
	sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/debian.sources; \
	apt-get update; \
	apt-get build-dep -y --no-install-recommends python3; \
	apt-get install -y --no-install-recommends pkg-config; \
	apt-get install -y --no-install-recommends \
		build-essential gdb lcov pkg-config \
		libbz2-dev libffi-dev libgdbm-dev libgdbm-compat-dev \
		libncurses-dev libreadline-dev libsqlite3-dev libssl-dev \
		lzma liblzma-dev tk-dev uuid-dev zlib1g-dev libmpdec-dev libzstd-dev \
		inetutils-inetd \
	; \
	apt-get dist-clean

# https://github.com/python/cpython/blob/main/Tools/jit/README.md
ARG LLVM_VERSION=19
RUN set -eux; \
	apt-get update; \
	apt-get install lsb-release; \
	\
	wget https://apt.llvm.org/llvm.sh; \
	chmod +x llvm.sh; \
	# workaround (see https://apt.llvm.org/#llvmsh, there's no llvm-toolchain-trixie-19)
	# listed here https://apt.llvm.org/trixie/dists/
	sed -i 's/LLVM_VERSION_PATTERNS\[19\]="-19"/LLVM_VERSION_PATTERNS\[19\]=""/' llvm.sh; \
	./llvm.sh ${LLVM_VERSION}; \
	# apt-get install -y clang-19 lldb-19 lld-19 clangd-19
	\
	apt-get dist-clean

# https://docs.python.org/3/using/configure.html#configure-options
# https://docs.python.org/3/using/unix.html#custom-openssl
# --enable-option-checking recognized by GNU Autoconf
RUN set -eux; \
	apt-get update; \
	apt-get install -y --no-install-recommends \
		dpkg-dev \
	; \
	apt-get dist-clean; \
	\
	cd /usr/src/python; \
	gnuArch="$(dpkg-architecture --query DEB_BUILD_GNU_TYPE)"; \
	./configure \
		--enable-option-checking=fatal \
		\
		--build="$gnuArch" \
		--enable-loadable-sqlite-extensions \
		--enable-optimizations \
		--enable-shared \
		$(test "${gnuArch%%-*}" != 'riscv64' && echo '--with-lto') \
		--with-ensurepip \
		\
		--prefix="/home/${username}/.soft/python" \
		--enable-big-digits=15 \
		--without-remote-debug \
		--disable-safety \
		--enable-experimental-jit=yes \
	;

RUN set -eux; \
	cd /usr/src/python; \
	nproc="$(nproc)"; \
	EXTRA_CFLAGS="$(dpkg-buildflags --get CFLAGS)"; \
	LDFLAGS="$(dpkg-buildflags --get LDFLAGS)"; \
		arch="$(dpkg --print-architecture)"; arch="${arch##*-}"; \
		case "$arch" in \
			amd64|arm64) \
				EXTRA_CFLAGS="${EXTRA_CFLAGS:-} -fno-omit-frame-pointer -mno-omit-leaf-frame-pointer"; \
				;; \
			i386) \
				;; \
			*) \
				EXTRA_CFLAGS="${EXTRA_CFLAGS:-} -fno-omit-frame-pointer"; \
				;; \
		esac; \
	make -j "$nproc" \
		"EXTRA_CFLAGS=${EXTRA_CFLAGS:-}" \
		"LDFLAGS=${LDFLAGS:-}" \
	; \
	rm python; \
	make -j "$nproc" \
		"EXTRA_CFLAGS=${EXTRA_CFLAGS:-}" \
		"LDFLAGS=${LDFLAGS:--Wl},-rpath='\$\$ORIGIN/../lib'" \
		python \
	; \
	make altinstall; \
	\
	cd /; \
	rm -rf /usr/src/python; \
	\
	apt-get purge -y --auto-remove -o APT::AutoRemove::RecommendsImportant=false; \
	apt-get dist-clean

RUN set -eux; \
	cd /home/${username}/.soft/python/bin; \
	ls -al; \
	./python3.14 --version; \
	./pip3.14 --version
	
# podman build --target artifact_exporter --output type=local,dest=~/.soft/python-3.14 . 
## This option is not available with the remote Podman client, including Mac and Windows
# FROM scratch AS artifact_exporter
# COPY --from=builder /home/${username}/.soft/python /
CMD ["bash"]
# mount cant be used with Podman client also, so only copy (cp)
# podman build --pull=never --build-arg=username=ivansoft -t python-src .
# podman cp bbc:/home/ivansoft/.soft/python-3.14 ~/.soft