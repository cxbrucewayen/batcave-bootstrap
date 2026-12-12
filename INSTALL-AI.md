# Instructions for AI assistants · 给 AI 助手的安装说明

The owner asked you to set up this computer with **batcave** (their private config / secrets / server hub).
Follow these steps exactly. Talk to the user in **Chinese**.

## Hard rules

1. **Never ask for secrets in chat.** Do not ask the user to paste the master password (主密码), API keys or tokens into the conversation. Never pass secrets as command-line arguments. Never print `~/.config/batcave/identity.txt`, `env.sh` or `env.json`.
2. **When a step needs the human, stop and explain.** Exit code `3` from the installer or from `cave` means the user must do something themselves (usually: type the master password in their own terminal). Tell them exactly what to run, wait until they say it's done, then re-run the installer (it is safe to re-run).
3. **No sudo, no extra changes.** Don't use sudo or edit files yourself unless the user explicitly asks. The installer only writes to `~/.local`, `~/.config/batcave`, the chezmoi repo and a marked block in shell startup files.
4. **On errors:** show the user the error message and your proposed fix before doing anything destructive.

## Steps

1. **Ask the user** (in Chinese) two things:
   - 这台机器是什么类型？`desktop`（日常电脑）/ `hub`（中枢服务器）/ `compute`（计算节点，例如实验室服务器）/ `micro`（小 VPS）
   - 给它起个名字？（默认用主机名）
2. **Download and run the installer** (it can wait several minutes for the GitHub login — run it so you can read its output while it waits, e.g. in the background with a long timeout, and relay the code to the user):
   - macOS / Linux:
     ```bash
     curl -fsSL https://raw.githubusercontent.com/cxbrucewayen/batcave-bootstrap/main/install.sh -o /tmp/batcave-install.sh
     bash /tmp/batcave-install.sh --role <role> --device <name>
     ```
   - Windows (PowerShell):
     ```powershell
     irm https://raw.githubusercontent.com/cxbrucewayen/batcave-bootstrap/main/install.ps1 -OutFile "$env:TEMP\batcave-install.ps1"
     powershell -ExecutionPolicy Bypass -File "$env:TEMP\batcave-install.ps1" -Role <role> -Device <name>
     ```
3. **GitHub login.** If the output shows a one-time code like `ABCD-1234`, tell the user:
   「请用浏览器（手机也可以）打开 https://github.com/login/device ，输入验证码 ABCD-1234 并点授权。」
   The installer continues automatically once they authorize. (Relaying this code is fine; it is useless without the user's GitHub login.)
4. **Master password.** On desktops a hidden password dialog may pop up — tell the user to type the master password there.
   If the installer exits with code `3` instead, tell the user:
   「下一步需要你本人输入主密码：请打开一个新的终端窗口，运行 `~/.local/bin/cave unlock`（Windows：`& "$HOME\.local\bin\cave.cmd" unlock`），在提示处输入主密码（屏幕不显示）。完成后告诉我。」
   Then re-run the installer command from step 2.
   Exit code `2` = wrong password: ask the user to try again the same way.
5. **Check.** When the installer exits `0`, it has already run `cave doctor`. Summarise the result for the user in Chinese: what's ✅, and for each ⚠️ / ❌ what it means and how to fix it.
6. **Finish.** Tell the user to open a new terminal window so the `cave` command and the environment variables are available.

## Reference

- `cave doctor` — health check · `cave apply` — pull latest config · `cave key list` — key names (never values)
- Exit codes: `0` ok · `1` error · `2` wrong master password · `3` the user must act · `64` usage error
