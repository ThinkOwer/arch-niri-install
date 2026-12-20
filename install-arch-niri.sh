#!/usr/bin/env bash
# ============================================================
#  Arch Linux + niri 一键安装脚本
#  运行环境：archiso 启动盘（root 用户）
#  日志：/tmp/arch-install.log
# ============================================================
set -uo pipefail

LOG=/tmp/arch-install.log
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

C_C=$'\033[1;36m'; C_R=$'\033[1;31m'; C_Y=$'\033[1;33m'; C_0=$'\033[0m'
say()  { printf '\n%s==> %s%s\n' "$C_C" "$*" "$C_0"; }
note() { printf '%s    %s%s\n' "$C_Y" "$*" "$C_0"; }
die()  { printf '\n%s[失败] %s%s\n' "$C_R" "$*" "$C_0"; printf '完整日志：%s\n' "$LOG"; exit 1; }
ask()  { local p="$1" d="${2:-}"; printf '%s' "$p" > /dev/tty; read -r ASK < /dev/tty || ASK=""; ASK="${ASK:-$d}"; }

[ "$(id -u)" -eq 0 ] || die "请用 root 运行"

say "1/7 环境检查"
if [ -d /sys/firmware/efi ]; then BOOTMODE=uefi; else BOOTMODE=bios; fi
note "启动模式：$BOOTMODE"
if [ "$(cat /sys/firmware/efi/fw_platform_size 2>/dev/null || echo x)" = "64" ] || [ "$BOOTMODE" = uefi ]; then
    BOOTMODE=uefi
fi

ok=0
for i in 1 2 3; do
    if curl -fsS --max-time 8 -o /dev/null "https://mirrors.tuna.tsinghua.edu.cn/archlinux/" ; then ok=1; break; fi
    note "网络检查第 $i 次失败，重试…"
done
[ "$ok" = 1 ] || die "网络不通，先解决联网再跑"
note "网络正常"

say "2/7 选择目标磁盘"
lsblk -d -o NAME,SIZE,TYPE,MODEL,TRAN
DEFAULT=""
for d in /sys/block/*; do
    n=$(basename "$d")
    case "$n" in loop*|sr*|zram*|dm-*|ram*) continue;; esac
    [ "$(cat "$d/removable" 2>/dev/null || echo 0)" = "0" ] || continue
    if [ -b "/dev/$n" ]; then DEFAULT="/dev/$n"; break; fi
done
note "（U 盘启动盘会被自动排除）"
ask "要整盘清空的磁盘 [回车用 $DEFAULT]：" "$DEFAULT"
TARGET="$ASK"
[ -b "$TARGET" ] || die "$TARGET 不是块设备"
case "$TARGET" in *[0-9]) die "这是分区不是整块盘，请输入如 /dev/sda";; esac
if [ "$(cat "/sys/block/$(basename "$TARGET")/removable" 2>/dev/null || echo 0)" = "1" ]; then
    die "$TARGET 是可移动设备（U 盘/SD 卡），拒绝操作"
fi
printf '\n%s即将被清空，当前内容：%s\n' "$C_R" "$TARGET"
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT "$TARGET"
ask "确认抹掉以上全部数据，请输入 ERASE ：" ""
[ "$ASK" = "ERASE" ] || die "已取消，未做任何修改"

say "3/7 账户信息"
ask "用户名（小写英文，回车默认 niri）：" "niri"
UNAME="$ASK"
[[ "$UNAME" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "用户名不合法（只能小写字母、数字、下划线、横线）"
while :; do
    printf '设置密码：' > /dev/tty; read -r -s UPASS < /dev/tty; printf '\n' > /dev/tty
    printf '再输一次：' > /dev/tty; read -r -s U2 < /dev/tty; printf '\n' > /dev/tty
    if [ -n "$UPASS" ] && [ "$UPASS" = "$U2" ]; then break; fi
    printf '两次不一致或为空，重来\n' > /dev/tty
done
RPASS="$UPASS"
ask "要装 Firefox 浏览器吗？[Y/n]：" "Y"
case "$ASK" in y|Y) INSTALL_FIREFOX=1;; *) INSTALL_FIREFOX=0;; esac

say "4/7 换源 + 分区 + 格式化"
printf '%s\n' \
 'Server = https://mirrors.tuna.tsinghua.edu.cn/archlinux/$repo/os/$arch' \
 'Server = https://mirrors.ustc.edu.cn/archlinux/$repo/os/$arch' \
 'Server = https://mirrors.aliyun.com/archlinux/$repo/os/$arch' \
 > /etc/pacman.d/mirrorlist
pacman -Sy --noconfirm || die "pacman -Sy 失败"

umount -R /mnt 2>/dev/null || true
swapoff -a 2>/dev/null || true
sgdisk --zap-all "$TARGET"                      || die "清空分区表失败（磁盘被占用？）"
sgdisk -n 1:0:+1M   -t 1:ef02 -c 1:bios_boot "$TARGET" >/dev/null || die "分区失败"
sgdisk -n 2:0:+512M -t 2:ef00 -c 2:EFI       "$TARGET" >/dev/null || die "分区失败"
sgdisk -n 3:0:0     -t 3:8300 -c 3:Arch      "$TARGET" >/dev/null || die "分区失败"
udevadm settle
blockdev --rereadpt "$TARGET" 2>/dev/null || true
sleep 1
[ -b "${TARGET}2" ] && [ -b "${TARGET}3" ] || die "分区没有生效，重跑一次脚本即可"

mkfs.fat -F32 -n EFI "${TARGET}2" || die "格式化 ESP 失败"
mkfs.ext4 -F -L Arch  "${TARGET}3" || die "格式化根分区失败"
mount "${TARGET}3" /mnt      || die "挂载失败"
mount --mkdir "${TARGET}2" /mnt/boot || die "挂载 ESP 失败"

say "5/7 安装系统（2 核机器大概 10-25 分钟，别中断）"
PKGS=(
  base base-devel linux intel-ucode
  grub efibootmgr sudo nano vim man-db networkmanager
  niri xwayland-satellite
  pipewire pipewire-pulse pipewire-alsa wireplumber alsa-utils
  polkit xdg-desktop-portal-gnome xdg-desktop-portal-gtk
  waybar foot fuzzel mako swaybg swaylock wl-clipboard grim slurp
  brightnessctl htop
  ttf-dejavu noto-fonts noto-fonts-cjk noto-fonts-emoji
  fcitx5 fcitx5-chinese-addons fcitx5-gtk fcitx5-qt
  zram-generator
)
[ "$INSTALL_FIREFOX" = 1 ] && PKGS+=(firefox)
pacstrap -K --noconfirm /mnt "${PKGS[@]}" || die "pacstrap 失败：网络抖动就重跑本脚本（会重新分区，可接受）；报包名不存在请把报错发我"

say "6/7 写入系统配置"
genfstab -U /mnt >> /mnt/etc/fstab
cp /etc/pacman.d/mirrorlist /mnt/etc/pacman.d/mirrorlist

cat > /mnt/root/setup.sh <<'SETUP'
#!/usr/bin/env bash
set -euo pipefail
UNAME="$1"; UPASS="$2"; RPASS="$3"

ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
hwclock --systohc

sed -i '/^#en_US.UTF-8 UTF-8/s/^#//; /^#zh_CN.UTF-8 UTF-8/s/^#//' /etc/locale.gen
locale-gen
echo 'LANG=zh_CN.UTF-8' > /etc/locale.conf
echo 'KEYMAP=us' > /etc/vconsole.conf
echo 'arch-niri' > /etc/hostname
printf '127.0.0.1 localhost\n::1 localhost\n127.0.1.1 arch-niri.localdomain arch-niri\n' > /etc/hosts

# 3.7G 内存无 swap，用 zram 顶一下
cat > /etc/systemd/zram-generator.conf <<'Z'
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
Z

# 输入法环境变量（登录 shell 起 niri 时继承）
cat > /etc/profile.d/fcitx5.sh <<'F'
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx
export XMODIFIERS=@im=fcitx
F

sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

useradd -m -G wheel -s /bin/bash "$UNAME"
echo "$UNAME:$UPASS" | chpasswd
echo "root:$RPASS" | chpasswd
systemctl enable NetworkManager
SETUP
chmod +x /mnt/root/setup.sh
arch-chroot /mnt /root/setup.sh "$UNAME" "$UPASS" "$RPASS" || die "系统配置阶段失败"
rm -f /mnt/root/setup.sh

say "7/7 安装引导 GRUB"
if [ "$BOOTMODE" = uefi ]; then
    arch-chroot /mnt grub-install --target=x86_64-efi --efi-directory=/boot \
        --bootloader-id=ARCH --recheck || die "grub-install(EFI) 失败"
    arch-chroot /mnt grub-install --target=x86_64-efi --efi-directory=/boot \
        --removable --recheck >/dev/null 2>&1 || note "removable 备份引导写入失败（不影响）"
else
    arch-chroot /mnt grub-install --target=i386-pc --recheck "$TARGET" || die "grub-install(BIOS) 失败"
fi
arch-chroot /mnt grub-mkconfig -o /boot/grub/grub.cfg || die "生成 grub.cfg 失败"

printf '\n%s'
cat <<EOF
============================================================
 装完了
 用户名：$UNAME     主机名：arch-niri     时区：Asia/Shanghai
 接下来：
   1) 拔掉 U 盘
   2) 开机进启动菜单选 "ARCH"（或硬盘）
   3) 用 $UNAME 登录，执行：niri-session
   4) 进桌面后按 Mod+T 开终端，粘这行把输入法和状态栏挂上：
      printf '%s\n' 'spawn-at-startup "waybar"' 'spawn-at-startup "fcitx5" "-d"' >> ~/.config/niri/config.kdl
============================================================
EOF
printf '%s\n' "$C_0"

ask "现在就重启吗？[y/N]：" "N"
case "$ASK" in
    y|Y) umount -R /mnt 2>/dev/null || true; sync; reboot;;
    *)   note "已停在安装盘环境。手动重启用 reboot（记得拔 U 盘）";;
esac
