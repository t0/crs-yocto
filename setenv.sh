export ROOT=$(readlink -f $(dirname "$BASH_SOURCE"))

export TEMPLATECONF=$ROOT/meta-t0-crs/conf/templates/t0-crs
export PATH=$PATH:$ROOT/meta-xilinx/meta-xilinx-core/gen-machine-conf

source $ROOT/poky/oe-init-build-env build

BUILD_SERVER=${BUILD_SERVER:-straylight}
BUILD_BASE=${BUILD_BASE:-autobuild}

build-rootfs() {
    # Tags ride along because GIT_DESCRIBE (git-describe.bbclass) derives the
    # firmware version from them; plain `git push` doesn't transfer tags, and
    # --follow-tags only handles annotated ones. -f keeps re-pointed tags
    # (e.g. a re-cut rc) in sync too.
    git push -f $BUILD_SERVER:$BUILD_BASE HEAD:rootfs 'refs/tags/*:refs/tags/*'
}

build-cosim() {
    # The firmware build (as build-rootfs), then crs-mkids' cosimulation
    # against it (hooks/cosim); fetch-cosim-report brings back its report.
    git push -f $BUILD_SERVER:$BUILD_BASE HEAD:cosim 'refs/tags/*:refs/tags/*'
}

fetch-cosim-report() {
    # usage: fetch-cosim-report [hash]
    #
    # The latest cosimulation autobuild's test report (or the one for hash),
    # as <hash>-report.html here: self-contained, all its tests' results.
    # (Each test's own logs and waveforms stay on the build server, beside
    # it, in its run directory.)
    local path
    path=$(ssh "$BUILD_SERVER" "cd $BUILD_BASE/autobuild && \
        ls -td ${1}*-cosim/crs-mkids/c/x86_64/cosim/runs/*/report.html \
        2>/dev/null | head -n1") || return
    if [ -z "$path" ]; then
        echo "fetch-cosim-report: no cosimulation report for hash ${1:-(unset)} found" >&2
        return 1
    fi
    echo "$BUILD_SERVER:$BUILD_BASE/autobuild/$path"
    scp -p "$BUILD_SERVER:$BUILD_BASE/autobuild/$path" "${path%%-*}-report.html"
}

fetch-collateral() {
    # usage: fetch-collateral <collateral> <hash>
    #
    # When hash is not provided (which is probably the most ergonomically
    # plausible case), this fetches the most recent successfully built
    # collateral, so it will reach past failed builds. Because the filename has
    # the hash embedded in it, this situation should be fairly noticeable.
    local path hash
    path=$(ssh "$BUILD_SERVER" \
        "cd $BUILD_BASE/autobuild && ls -td ${2}*-rootfs/$1 2>/dev/null | head -n1") || return
    if [ -z "$path" ]; then
	    echo "fetch-wic: no collateral matching $1 for hash ${2:-(unset)} found" >&2
        return 1
    fi
    hash="${path%%-rootfs/*}"
    scp -p "$BUILD_SERVER:$BUILD_BASE/autobuild/$path" "${hash}-$(basename $1)"
}

fetch-dcp() {
    fetch-collateral 'build/tmp/work/cortexa72-cortexa53-poky-linux/crs-rfmux-bitstream/*/tcl/hw/hw.runs/impl_1/bd_wrapper_routed.dcp' $1
}

fetch-wic() {
    fetch-collateral 'build/tmp/deploy/images/t0-crs/t0-crs-image-t0-crs.wic' $1
}

fetch-uboot() {
    fetch-collateral 'build/tmp/deploy/images/t0-crs/boot.bin' $1
}

fetch-fsbl() {
    fetch-collateral 'build/tmp/deploy/images/t0-crs/fsbl-t0-crs.elf' $1
}

fetch-cosim() {
    # usage: fetch-cosim [hash]
    #
    # The part of an autobuild's deploy directory (build/tmp/deploy) that
    # system-level cosimulation (crs-mkids, c/x86_64/cosim) boots, its image
    # and SDK, into <hash>-deploy/ here, laid out as there: its
    # COSIM_COLLATERAL. Without hash, the latest build that got as far as the
    # SDK, by build-rootfs or build-cosim. (build-cosim runs the cosimulation
    # on the build server, against its own deploy directory, with no copying.)
    local image=images/t0-crs/t0-crs-image-t0-crs.wic
    local sdk=sdk/t0-cosim-sdk-x86_64.sh
    local path hash
    path=$(ssh "$BUILD_SERVER" "cd $BUILD_BASE/autobuild && \
        ls -td ${1}*-rootfs/build/tmp/deploy/$sdk ${1}*-cosim/build/tmp/deploy/$sdk \
        2>/dev/null | head -n1") || return
    if [ -z "$path" ]; then
        echo "fetch-cosim: no build with an SDK for hash ${1:-(unset)} found" >&2
        return 1
    fi
    path=${path%/$sdk}
    hash=${path%%-*}
    mkdir -p "$hash-deploy/$(dirname $image)" "$hash-deploy/$(dirname $sdk)" &&
        scp -p "$BUILD_SERVER:$BUILD_BASE/autobuild/$path/$image" "$hash-deploy/$image" &&
        scp -p "$BUILD_SERVER:$BUILD_BASE/autobuild/$path/$sdk" "$hash-deploy/$sdk" &&
        echo "COSIM_COLLATERAL=$(pwd)/$hash-deploy"
}

fetch-release() {
    fetch-wic
    fetch-uboot
    fetch-fsbl
}
