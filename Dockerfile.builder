FROM alpine:latest
RUN apk add --no-cache \
        grub \
        grub-bios \
        parted \
        e2fsprogs \
        util-linux \
        qemu-img \
        dosfstools \
        bash \
        coreutils \
        gzip
COPY scripts/image-build.sh /image-build.sh
RUN chmod +x /image-build.sh
ENTRYPOINT ["/image-build.sh"]
