# runtime/vendor — 钉版输入的自留备用源（CAS）

`runtime/build-runtime.sh` 的 `fetch()` 在官方源与主回落都失败时，会尝试
`$RUNTIME_INPUT_STORE_URL/sha256-<期望哈希>`（见脚本 103–140 行）。
本目录即该内容寻址备用源：文件名一律 `sha256-<64位小写哈希>`，与脚本内 pin 表逐字对应。

- `sha256-da329490…1439` = `proot_5.1.107.105_aarch64.deb`
- `sha256-34ffe545…e388` = `proot_5.1.107.105_x86_64.deb`

背景：Termux 官方源会轮换下架旧版本（2026-12-27 该 proot 版本 404，托管构建即挂）。
以上两份取自 USTC Termux 镜像（`mirrors.ustc.edu.cn/termux/termux-main/pool/main/p/proot/`），
入库前已核对与上游 pin 的 SHA-256 完全一致。

维护规则：上游 pin 版本变更时同步替换对应文件；新增文件必须先验证哈希再按 `sha256-<hash>` 命名，
错哈希会被 `fetch()` 直接拒收。
