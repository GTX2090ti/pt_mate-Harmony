# 当前支持的网站

本清单根据 `assets/sites/*.json` 的 `name` 与 `siteType` 整理，共 **42 个内置站点配置**。括号内为配置文件 ID；站点域名、登录方式和完整能力以对应 JSON 与应用内站点设置为准。

新增、删除或调整站点后，请同步更新本清单，并运行 `./generate_sites_manifest.sh` 更新 `assets/sites_manifest.json`。

## Gazelle（1）

- DIC Music（`dicmusic`）

## M-Team（1）

- M-Team（`mteam`）

## NexusPHP（13）

- 藏宝阁（`cbg`）
- 天枢（`dubhe`）
- 自由农场（`freefarm`）
- 好学（`hxpt`）
- 垃圾堆（`lajidui`）
- 幸运（`luckpt`）
- momentpt（`momentpt`）
- PTFans（`ptfans`）
- PT GTK（`ptgtk`）
- PTSKit（`ptskit`）
- PTZone（`ptzone`）
- 肉丝（`rousi`）
- 织梦（`zmpt`）

## NexusPHPWeb（24）

- AFUN（`afun`）
- 末日（`agsvpt`）
- Audiences（`audiences`）
- 比特校园（`btschool`）
- 财神（`cspt`）
- FRDS（`frds`）
- hdarea（`hdarea`）
- HDDolby（`hddolby`）
- HDFans（`hdfans`）
- 麒麟（`hdkyl`）
- HHanClub（`hhanclub`）
- 海棠PT（`htpt`）
- 老师（`nicept`）
- 皇后（`opencd`）
- OurBits（`ourbits`）
- 猪猪（`piggo`）
- ptt（`pttime`）
- 青蛙（`qingwapt`）
- SSD（`ssd`）
- TTG（`ttg`）
- U2Share（`u2share`）
- UBits（`ubits`）
- 杏坛（`xingtan`）
- 星陨阁（`xingyunge`）

## RousiPro（1）

- 肉丝Pro(beta)（`rousipro`）

## Unit3D（1）

- MonikaDesign（`monikadesign`）

## Web（1）

- JPopSuki（`jpopsuki`）

## 站点类型

应用当前定义的站点类型还包括 `Gazelle`、`RousiPro`、`Unit3D` 等。不同类型的认证方式不同：M-Team / NexusPHP / Unit3D 多使用 API Key 或访问令牌，RousiPro 使用 Passkey，NexusPHPWeb / Web / Gazelle 主要使用网页登录 Cookie。

自定义站点不能选择 `Web` 类型；该类型只用于内置的配置驱动适配。新增适配方法见 [网站配置文件编写指南](./SITE_CONFIGURATION_GUIDE.md)。
