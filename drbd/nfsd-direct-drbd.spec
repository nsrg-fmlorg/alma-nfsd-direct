# DRBD for the rebuilt kernel, and nfsd set to direct I/O at boot.  Not
# called kmod-drbd: dnf would then replace the module of the stock kernel,
# which has to stay for booting back into it.
%global krel 5.14.0-570.23.1.nfsddirect1.el9
%global kver %{krel}.x86_64
%global debug_package %{nil}
%global __strip /bin/true

Name:		nfsd-direct-drbd
Version:	9.2.14
Release:	1.570.23.1.nfsddirect1.el9
Summary:	DRBD and direct I/O setting for kernel %{kver}
License:	GPLv2+
URL:		https://github.com/nsrg-fmlorg/alma-nfsd-direct
Source0:	https://pkg.linbit.com/downloads/drbd/9/drbd-%{version}.tar.gz
Source1:	nfsd-direct.service
ExclusiveArch:	x86_64
BuildRequires:	gcc make patch systemd-rpm-macros
Requires:	kernel-core = %{krel}
Requires(post):	kmod systemd

%description
The DRBD %{version} modules built for kernel %{kver}, and a service that
has nfsd serve READ and WRITE with direct I/O when that kernel is running.

%prep
%setup -q -n drbd-%{version}

%build
make %{?_smp_mflags} KDIR=/lib/modules/%{kver}/build

%install
d=%{buildroot}/lib/modules/%{kver}/extra/drbd
mkdir -p $d %{buildroot}/etc/depmod.d
find . -name 'drbd*.ko' -exec install -m 644 {} $d/ \;
strip -g $d/*.ko
for m in $d/*.ko; do
	echo "override $(basename $m .ko) %{kver} extra/drbd"
done > %{buildroot}/etc/depmod.d/nfsd-direct-drbd.conf
install -D -m 644 %{SOURCE1} %{buildroot}%{_unitdir}/nfsd-direct.service

%post
/usr/sbin/depmod -a %{kver} || :
systemctl daemon-reload >/dev/null 2>&1 || :
systemctl enable nfsd-direct.service >/dev/null 2>&1 || :

%preun
[ $1 -gt 0 ] || systemctl disable nfsd-direct.service >/dev/null 2>&1 || :

%postun
[ ! -f /lib/modules/%{kver}/modules.order ] || /usr/sbin/depmod -a %{kver} || :

%files
%license COPYING
/lib/modules/%{kver}/extra/drbd
/etc/depmod.d/nfsd-direct-drbd.conf
%{_unitdir}/nfsd-direct.service
