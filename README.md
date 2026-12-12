# 🦇 batcave-bootstrap

[batcave](https://github.com/cxbrucewayen/batcave)（私有）的公开安装入口。这里只有安装步骤，**没有任何密钥或私人信息**。

## 三种装法

### ① 新电脑上已经有 AI 助手（Claude Code、Codex、Cursor、Orca……）

对它说一句：

> 按 https://github.com/cxbrucewayen/batcave-bootstrap 的说明，把这台电脑装成 batcave

AI 会按 [INSTALL-AI.md](INSTALL-AI.md) 操作。

### ② 什么都没有，自己粘贴一条命令

macOS / Linux（不需要 sudo）：

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/cxbrucewayen/batcave-bootstrap/main/install.sh)"
```

Windows（PowerShell）：

```powershell
irm https://raw.githubusercontent.com/cxbrucewayen/batcave-bootstrap/main/install.ps1 | iex
```

### ③ 新服务器

以后在手机 Orca 里对中枢的 AI 说"把服务器 x.x.x.x 加进来"即可（阶段 2 实现）。

## 你本人要做的事

1. 浏览器登录 GitHub（输入屏幕上的 8 位验证码）
2. 在弹出的密码框（或你自己的终端）里输入**主密码**——**不要把主密码发给 AI**
3. （阶段 2 以后）浏览器登录 Tailscale

其余全部自动完成，最后会自动体检。

## 安装脚本做了什么

- 安装 Node.js、GitHub CLI、chezmoi（macOS/Linux 装到 `~/.local`，Windows 用 winget），所有下载都校验 SHA-256
- 登录 GitHub，下载私有仓库 batcave
- 用主密码解锁保险箱，生成环境变量文件
- 在 `~/.bashrc`、`~/.profile`、`~/.zshenv` 里加一段带标记的代码（`# >>> batcave >>>`），其他内容不动
- 运行 `cave doctor` 体检

可以重复运行，不会重复安装。
