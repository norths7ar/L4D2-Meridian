# L4D2-Meridian

Meridian 是基于 [L4D2 Competitive Rework](https://github.com/SirPlease/L4D2-Competitive-Rework) 的求生之路 2 服务端框架，维护模式配置、插件、脚本和地图规则。当前以 **AstRedux 药役**为主，同时保留 Zone 系列药抗模式。

AstRedux 基于海洋空气开发的 AstMod（Amethyst）继续开发，支持 1–4 人游玩，难度随人数调整。

除 AstRedux 外，当前提供 ZoneMod 与 ZoneHunters 的 1v1～4v4，以及 ZoneRetro 4v4。

## 常用入口

- `!match` / `!chmatch` / `!rmatch`：进入、切换或重置模式。
- `!ast`：玩法调整菜单。
- `!mset`：地图设置菜单。
- `!si <时间> <数量>`：调整当前地图的特感波次。
- `!mapvote` / `!nextmap` / `!chaptervote`：地图与章节投票。

## 项目文档

- [框架配置架构](docs/architecture.md)
- [AstRedux 设计决策](docs/astredux-design.md)
- [游戏服配置与排障](docs/server-operations.md)
- [Azimuth：服务器安装、部署与监控](https://github.com/norths7ar/L4D2-Azimuth/blob/main/docs/server.md)
- [更新日志](docs/CHANGELOG.md)
- [开发计划](docs/ROADMAP.md)

### 详细配置文档

- [地图规则配置](docs/configuration/map-rules.md)
- [资源规则配置](docs/configuration/resource-rules.md)
- [准备、暂停与开局归位](docs/configuration/ready-pause.md)
- [特感 AI：行为与设计取舍](docs/configuration/special-infected-ai.md)
- [Tank AI：追击、越障与攻击取舍](docs/configuration/tank-ai.md)

## 来源与致谢

本项目此前维护的 AstMod 已归档至 `archive/astmod-legacy` 分支（`v1.3.0`），主线不再提供或维护。

框架与大量通用修复来自 [L4D2 Competitive Rework](https://github.com/SirPlease/L4D2-Competitive-Rework)。AstMod 原版由海洋空气维护，公开源码见 [L4D2-AstMod-Scriptings](https://github.com/Sglight/L4D2-AstMod-Scriptings)。其他插件保留各自作者信息；许可见 [LICENSE](LICENSE)。
