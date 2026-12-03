SUMMARY = "DORA hello world example"
LICENSE = "AGPL-3.0-only"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/AGPL-3.0-only;md5=73f1eb20517c55bf9493b7dd6e480788"

SRC_URI = "file://hello-world.c;subdir=source file://Makefile;subdir=source"
S = "${WORKDIR}/source"

do_compile() {
    oe_runmake CC="${CC}"
}

do_install() {
    install -d ${D}${ROOT_HOME}/hello-world
    install -m 0644 hello-world.c Makefile ${D}${ROOT_HOME}/hello-world/
    install -m 0755 hello-world ${D}${ROOT_HOME}/hello-world/
}

FILES:${PN} += "${ROOT_HOME}/hello-world"
