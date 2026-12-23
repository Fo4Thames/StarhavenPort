# 星泊港（Starhaven Port）

纯血鸿蒙（HarmonyOS NEXT）Star Citizen 伴侣应用，ArkTS 原生开发。
纯客户端直连 RSI 官方服务，无自有服务器；凭据只存本机安全存储，密码不落盘。
免费上架 AppGallery 计划中，源码按 **AGPLv3** 开源（见 `LICENSE` / `NOTICE`）。

## 功能

底部五栏：终端 / 商店 / 机库 / 工具 / 我的

- **终端**：舰船图鉴（Wiki 数据 + 汉化）
- **商店**：官方商店浏览、购物车、身份验证后应用内官方结算
- **机库**：机库/回购查看，熔毁/赠送/回购/CCU 升级规划（危险操作多重确认）
- **工具**：城市路线图（四大出生点沙盘 + 地铁式导航 + 避坑提醒）、萌新首飞任务链、好友社交（好友/私信/实时推送/搜索添加）、角色重置入口等
- **我的**：账号概览、多账号切换、设置（深色模式/默认出生城/开屏动画等）
- 桌面服务卡片：机库价值 / 信用点 / 服务器状态

## 出处与许可

协议层参考开源项目「星河避难所 RefugeNext」
（https://github.com/summerkirakira/RefugeNext，原作者 summerkirakira）。
经原作者在 Issue #11 确认按 AGPLv3 使用源码与汉化文件，本应用改名「星泊港」发布，
与原版区分。署名与商标声明见 `NOTICE`。

Star Citizen® 为 Cloud Imperium Rights LLC 的商标。本应用为非官方粉丝作品，
与 Cloud Imperium Games / RSI 无隶属关系。

## 构建

用 DevEco Studio 打开本工程，连接真机后运行 entry 模块即可。
签名请使用自己的开发者证书（`build-profile.json5` 中 signingConfigs 留空，
在 DevEco 中配置自动签名）。

## 说明

- 路线图底图为社区/Wiki 地图与自绘沙盘，来源标注在应用内各图下方。
- 游戏数据（任务报酬、路线等）随版本变动，以游戏内为准。
