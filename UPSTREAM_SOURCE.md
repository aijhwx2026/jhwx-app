# UPSTREAM_SOURCE.md — 上游来源、快照哈希与许可边界

> 记录日期：2026-12-27
> 本仓库（`/srv/jhwx-app`）是独立的 AGPL-3.0 开源 App 仓库（江湖万相手机执行体 fork），与闭源商业服务端仓库 `/srv/aiworkin` 物理隔离。

## 一、上游基线（已原样落盘并独立校验）

| 项 | 值 |
|---|---|
| 上游项目 | `dsh-go`（Flutter + 原生 Android/iOS，应用内包名 `dsh_app`，Android applicationId `io.github.ccch1mneyyy.dsh_app`） |
| 上游仓库 | `https://github.com/ccch1mneyyy/dsh-go` |
| 上游 commit | `9a2c6fe1f1323c2e1cf013cd44e453a0ef8190f2`（`main` 分支快照） |
| 上游版本 | `app/pubspec.yaml` `version: 2.3.3+1`；Dart SDK `^3.13.4`；CI 锁定 Flutter `3.47.7`（`.github/workflows/ci.yml` `FLUTTER_VERSION`） |
| 内嵌运行时版本 | DSH `0.3.0-rc.2` + Node `24.22.3` + pnpm `11.28.5`（`runtime/build-runtime.sh` pin） |
| 许可证 | **GNU AGPL v3（AGPL-3.0）**，见根目录 `LICENSE`；第三方声明见 `THIRD_PARTY_NOTICES.md`；资产约定见 `ASSETS.md` |
| 导入方式 | HK `/root/backups/dsh-upstream-20261227/dsh-Go-9a2c6fe1f1323c2e1cf013cd44e453a0ef8190f2` 全量 tar 流式传输至 `/srv/jhwx-app`，未裁剪任何目录或文件 |
| 纯上游基线 commit | **`c642005`**（`chore(上游基线): 原样导入 dsh-go 9a2c6fe 全量源码（AGPL-3.0，完整保留测试截图）`） |

### 完整性指纹（可复核）

在 `/srv/jhwx-app` 下排除 `.git` 计算所有普通文件的聚合 SHA-256：

```bash
(cd /srv/jhwx-app && find . -type f -not -path './.git/*' -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum)
# 期望输出：86c7efd5758578d7f7bf22bc73af22fbc592060fb8b614ddacd90ae1a4638c05
```

- 纯上游源码普通文件数：**12,947**（另有符号链接 **1** 个；提交进 git 索引条目 **12,948** 个，`.gitignore` 未丢弃任何源文件）。
- 源树聚合哈希与 HK 源目录聚合哈希**完全一致**：`86c7efd5758578d7f7bf22bc73af22fbc592060fb8b614ddacd90ae1a4638c05`。
- 工作树在 `c642005` 提交后 `git status` 干净。

### 测试截图全量保留（老板令「截图不要删」）

- `app/test` 下 **1,072 张 `.png` golden 截图**（约 320 MB）**100% 保留在仓库与基线 commit 中**，不做 `.gitignore` 排除、不删除、不移出目录。
- 说明：Flutter release APK 只打包 `pubspec.yaml` 声明的 `assets/`，不会把 `test/` 打进 APK，因此源码全量保留截图与「发行包不带非必要测试大图」天然兼容。

## 二、只读参考副本（不进本 git 仓库）

本机另存有上游 AIPDD 手机端快照的**只读参考副本**，放在 `/srv/jhwx-app` 仓库目录之外：

| 项 | 值 |
|---|---|
| 本地路径 | `/srv/jhwx-app-upstream-ref/awbot-app`（独立目录，非 `/srv/jhwx-app` 子目录，不会被本仓 git 跟踪） |
| 快照标识 | `awbot-app` snapshot `10a7cfd6f4722923f3c803be9b5741f8b4476265`（无 git 历史的工作快照；自带 `PROVENANCE.md`） |
| 版本 | `app/pubspec.yaml` `version: 1.8.5+2`；Dart SDK `^3.13.5`；根包名同为 `dsh_app` |
| 许可证 | **AGPL-3.0**（`LICENSE` 同为 AGPL v3，保留 `THIRD_PARTY_NOTICES.md` 与 `PROVENANCE.md`） |
| 普通文件数 / 测试 PNG 数 | **8,663** 个文件；`app/test` 下 **1,007** 张 `.png` 截图**同样 100% 保留** |
| 全树聚合 SHA-256（无 `.git`） | `56a52f3759c4d5077519f20c10bcd0df8a82d9b31096f3e0f379adeb17aba1da`（与 HK `inspect-awb/awbot-app` 全树聚合哈希完全一致） |

该参考副本仅用于在本仓库内做 **AGPL 对 AGPL** 的合入（合并 `packages/awbot_link` 与平台连接胶水层），绝不作为闭源服务端实现的参考材料外发或复制。

**合规补记（2026-12-28）**：`packages/awbot_link/**` 在 Phase A 合入时逐字取自该快照，其后本仓**未改任何逻辑**；本次为 19 个 `.dart` 文件补加 SPDX 许可头与出处说明（仅注释），并把该包登记进 `THIRD_PARTY_NOTICES.md` 的「awbot_link 协议包（AGPL-3.0-or-later）」条目。

## 三、许可与 clean-room 防火墙（硬边界）

1. **本仓开源 AGPL-3.0**：本仓包含 `dsh-go` 与 `awbot-app`（`packages/awbot_link` 及 App 侧适配代码）的修改/合入成果，整体按 **AGPL-3.0** 发布并公开对应源码（含构建脚本与本说明）。不得把本仓代码标记为闭源或专有许可。
2. **不进 `/srv/aiworkin`**：`/srv/aiworkin` 是闭源/Apache-2.0 兼容的商业服务端仓库。严禁从本仓或参考副本把 AGPL 源码、注释、翻译后的函数体复制进 `/srv/aiworkin`。
3. **服务端 clean-room 路线**：`/srv/aiworkin` 的「手机执行体（`/api/public/awbot/**`）服务端」只依据：
   - 上游公开文档《Agent-Bot方案》《AWBot手机接入方案》中的接口行为规格；
   - 对**原版 v1.8.5 APK** 的黑盒抓包报文（以及对本仓自行编译 APK 的黑盒网络抓包交叉核对——观测自己编译程序发出的网络字节同样属于黑盒网络观测）。
4. **对外发布前检查**：推送到公网 git 远端、创建 Release、分发签名 APK 均属对外发布动作，**必须先经老板明确确认**（红线：本地 commit 可以，未经批准绝不 `git push`）。正式分发 Release 前须确认：
   - `LICENSE`、`THIRD_PARTY_NOTICES.md`、`ASSETS.md` 保留完整；
   - 随 Release 附上对应完整源码（满足 AGPL-3.0 §6「对应源码」义务）；
   - 签名密钥（`.jks`/`key.properties`）**不入库**，沿用独立新建的江湖万相签名密钥（与上游 DSH / AWBot 签名均不同，存量上游安装包不能直接覆盖升级，属预期行为，需在发布说明中写明）。
