#!/bin/sh
# Rebuild the AlmaLinux 9.6 kernel 5.14.0-570.23.1.el9_6 as binary RPMs
# with a patch series added through the spec's own hook
# (linux-kernel-test.patch) and ".nfsddirect1" in the release, so the
# result installs beside the stock kernel and is told apart by uname -r.
# Runs as root in an almalinux:9 container; the RPMs end up in $OUT.
#   SERIES  directory of git format-patch files (default el9/series; the
#           block-layer patches in el9k/series are against a later 9.x
#           and do not apply to 570)
set -eux
V=5.14.0-570.23.1.el9_6
BUILDID=${BUILDID:-.nfsddirect1}
S=$(cd "$(dirname "$0")/.." && pwd)
SERIES=${SERIES:-$S/el9/series}
OUT=${OUT:-$S/out}
dnf -y -q install dnf-plugins-core rpm-build git xz cpio
dnf config-manager --set-enabled crb
cd /root
curl -fsSLO "https://vault.almalinux.org/9.6/BaseOS/Source/Packages/kernel-$V.src.rpm"
rpm -i kernel-$V.src.rpm
SRC=/root/rpmbuild/SOURCES
SPEC=/root/rpmbuild/SPECS/kernel.spec

# Apply the series to the plain source tree and hand the spec one diff of
# the result, so that what rpmbuild applies is exactly what git applied.
T=$(ls $SRC/linux-*.tar.xz); D=$(basename ${T%.tar.xz})
mkdir -p /root/p && cd /root/p
tar xJf $T
cd $D
git init -q
git add -- "$PWD"
git -c user.name=b -c user.email=b@b commit -q -m base
for p in "$SERIES"/*.patch; do
	if git apply --index "$p"; then echo "applied: $(basename $p)"
	elif git apply --index -C1 "$p"; then echo "applied with one line of context: $(basename $p)"
	else echo "REJECT: $(basename $p)"; exit 1
	fi
done
git diff --cached --stat | tail -1
git diff --cached > $SRC/linux-kernel-test.patch
cd /root && rm -rf /root/p

sed -i "s/^# define buildid .local/%define buildid $BUILDID/" $SPEC
grep -n '^%define buildid' $SPEC
dnf -y -q builddep --define 'with_baseonly 1' $SPEC
# baseonly: no debug, realtime or tools variants.  The series changes
# what nfsd and sunrpc export, so the kABI checks are off.
rpmbuild -bb --target x86_64 --with baseonly --without debuginfo \
	--without kabichk --without kabidwchk --without selftests $SPEC
mkdir -p $OUT
cp /root/rpmbuild/RPMS/x86_64/*.rpm $OUT/
ls -l $OUT
