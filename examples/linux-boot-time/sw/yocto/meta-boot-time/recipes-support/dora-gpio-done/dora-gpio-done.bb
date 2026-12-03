SUMMARY = "Assert the RocketStandalone measurement-done GPIO"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://dora-gpio-done.c"
S = "${WORKDIR}"

do_compile() {
    ${CC} ${CFLAGS} ${LDFLAGS} -o dora-gpio-done dora-gpio-done.c
}

do_install() {
    install -d ${D}${sbindir}
    install -m 0755 dora-gpio-done ${D}${sbindir}/dora-gpio-done
}
