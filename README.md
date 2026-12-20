# arch-niri-install

Arch Linux + niri 一键安装脚本（在 archiso 启动盘环境里以 root 运行）。

## 用法

在 archiso 的 tty 里执行：

```bash
curl -fsSL "https://aka.doubaocdn.com/s/zRtOQhqcPR" -o /root/ai.sh && bash /root/ai.sh
```

私有仓库直连需要带令牌：

```bash
curl -fsSL -H "Authorization: token <你的令牌>" \
  "https://gitee.com/thinkower/arch-niri-install/raw/master/install-arch-niri.sh" -o /root/ai.sh
bash /root/ai.sh
```

## 脚本做了什么

1. 检查启动模式（UEFI / Legacy）与网络
2. 选择目标磁盘（自动排除 U 盘等可移动设备，需输入 `ERASE` 二次确认）
3. 换清华 / 中科大 / 阿里云镜像源
4. GPT 分区：1MiB bios_boot + 512MiB ESP + 剩余 ext4 根分区
5. pacstrap 安装：base、linux、intel-ucode、niri、waybar、foot、fuzzel、mako、fcitx5、pipewire、NetworkManager 等
6. 配置：Asia/Shanghai 时区、zh_CN.UTF-8、zram 内存压缩、wheel 组 sudo、fcitx5 环境变量
7. 安装 GRUB（UEFI 时额外写一份 removable 备份引导）
8. 打印后续步骤并询问是否重启

## 装完之后

登录后执行 `niri-session`，进入桌面按 `Mod+T` 打开终端，追加：

```bash
printf '%s\n' 'spawn-at-startup "waybar"' 'spawn-at-startup "fcitx5" "-d"' >> ~/.config/niri/config.kdl
```

## 说明

- 整盘清空操作，**不可逆**，请先确认数据已备份
- 适用于 UEFI(64bit) 与 Legacy BIOS 两种启动方式
- 低配机器（2 核 + 4G 内存）安装耗时约 15–30 分钟
