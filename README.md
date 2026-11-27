# AzurLua-TrialParty

**试用编队** · trial.party **0.3.4**

Author: **horizon8964** · [MIT](LICENSE) · Windows x64

This repository contains only this optional mod. The loader and EXE manager are maintained separately in **AzurLua**.

## 安装 / Install

1. 先安装独立仓库 AzurLua 的 EXE 加载器（推荐 0.2.13，运行时脚本需 0.2.12+）。
2. 从本仓库 Releases 下载 `trial.party-0.3.4.zip`。
3. 在管理器点击 **导入 Lua 模组**，选择 ZIP 后勾选启用；导入默认关闭。
4. 正常启动游戏进入大世界，在管理器打开此模组配置。

## 使用

三个位置分别选择不同角色、1～100 级、0～12 临阶、0～6 定弦及五槽装备。支持继承、不装备或本地配置。空位自动跳过并保留设置。默认 **F8** 应用／还原，可自定义快捷键。保存配置不自动应用；重启不重放命令。使用已有队员的战斗实例身份，不改变账号拥有状态。服务端最终伤害缩放仍需单独验证。

## Tests and packaging

Build the separate AzurLua source, then run:

```powershell
powershell -ExecutionPolicy Bypass -File .\test.ps1 -LoaderRoot ..\AzurLua
python tools/package.py --output release
```

The test fixture/runtime are supplied by the loader tree; module source is only under `mod/`. Packaging creates one ZIP that the manager can import and refuses to overwrite an existing archive.

## Compatibility

Currently tested on the Chinese client. Other clients and game versions require runtime/API validation. No game models, textures, executables, personal configuration or runtime logs are included.
