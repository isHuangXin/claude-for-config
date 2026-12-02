#!/bin/bash
set -euo pipefail

NODE_VERSION="v20.18.0"
NODE_DIR="$HOME/node"
NPM_REGISTRY="https://registry.npmmirror.com"

# 模型名：可通过环境变量传入，例如 MODEL=xxx bash 本脚本
# 未传入时写入占位值，请在看过 /models 后用 sed 替换
MODEL="${MODEL:-REPLACE_WITH_MODEL_ID}"

# 设置 SKIP_INSTALL=1 可跳过 [1/4] 和 [2/4]，只重写配置
SKIP_INSTALL="${SKIP_INSTALL:-0}"

export PATH="$NODE_DIR/bin:$PATH"

if [ "$SKIP_INSTALL" != "1" ]; then
    echo "=== [1/4] 安装 Node.js（用户目录，走 npmmirror，无需 root）==="
    if ! command -v node >/dev/null 2>&1; then
        case "$(uname -m)" in
            x86_64)  ARCH="x64" ;;
            aarch64) ARCH="arm64" ;;
            *) echo "不支持的架构：$(uname -m)" >&2; exit 1 ;;
        esac

        TARBALL="node-${NODE_VERSION}-linux-${ARCH}.tar.xz"
        URL="${NPM_REGISTRY}/-/binary/node/${NODE_VERSION}/${TARBALL}"
        TMP_FILE="$(mktemp -d)/${TARBALL}"

        echo "下载：$URL"
        curl -fL --max-time 300 -o "$TMP_FILE" "$URL"

        mkdir -p "$NODE_DIR"
        if ! tar -xJf "$TMP_FILE" -C "$NODE_DIR" --strip-components=1; then
            echo "解压失败，请确认系统已安装 xz（xz-utils），或改用 .tar.gz 版本。" >&2
            exit 1
        fi
        rm -f "$TMP_FILE"

        if ! grep -q 'HOME/node/bin' "$HOME/.bashrc" 2>/dev/null; then
            echo 'export PATH=$HOME/node/bin:$PATH' >> "$HOME/.bashrc"
        fi
    fi

    echo "Node.js version: $(node -v)"
    echo "npm version: $(npm -v)"

    echo ""
    echo "=== [2/4] 安装 Claude Code CLI 和 Copilot API Proxy ==="
    npm config set registry "$NPM_REGISTRY"
    npm uninstall -g copilot-api || true
    npm install -g @jeffreycao/copilot-api@latest --force
    npm install -g @anthropic-ai/claude-code
else
    echo "已跳过安装步骤（SKIP_INSTALL=1）"
fi

echo ""
echo "=== [3/4] 创建 Claude Code 配置文件（上游：GitHub Copilot）==="
mkdir -p "$HOME/.claude"
MODEL="$MODEL" node <<'SETTINGS'
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");

const settingsPath = path.join(os.homedir(), ".claude", "settings.json");
const exists = fs.existsSync(settingsPath);
const settings = exists ? JSON.parse(fs.readFileSync(settingsPath, "utf8")) : {};

if (!settings || typeof settings !== "object" || Array.isArray(settings)) {
    throw new Error("现有 settings.json 必须是 JSON 对象，已停止写入。");
}
if (settings.env !== undefined &&
    (!settings.env || typeof settings.env !== "object" || Array.isArray(settings.env))) {
    throw new Error("现有 settings.json 的 env 必须是 JSON 对象，已停止写入。");
}

const model = process.env.MODEL;
settings.model = model;
settings.env = {
    ...settings.env,
    ANTHROPIC_BASE_URL: "http://127.0.0.1:4141",
    ANTHROPIC_AUTH_TOKEN: "dummy",
    ANTHROPIC_MODEL: model,
    ANTHROPIC_SMALL_FAST_MODEL: model,
    ANTHROPIC_DEFAULT_OPUS_MODEL: model,
    ANTHROPIC_DEFAULT_SONNET_MODEL: model,
    ANTHROPIC_DEFAULT_HAIKU_MODEL: model,
    DISABLE_NON_ESSENTIAL_MODEL_CALLS: "1",
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: "1",
    NO_PROXY: "127.0.0.1,localhost",
    no_proxy: "127.0.0.1,localhost"
};

if (exists) {
    const timestamp = new Date().toISOString().replace(/[:.]/g, "-");
    const backupPath = `${settingsPath}.bak.${timestamp}`;
    fs.copyFileSync(settingsPath, backupPath, fs.constants.COPYFILE_EXCL);
    console.log(`原配置已备份至：${backupPath}`);
}

fs.writeFileSync(settingsPath, JSON.stringify(settings, null, 2) + "\n", { mode: 0o600 });
console.log(`配置已写入：${settingsPath}`);
console.log(`默认模型：${model}`);
SETTINGS

echo ""
echo "=== [4/4] 环境搭建完成 ==="
echo ""
echo "接下来请手动执行："
echo ""
echo "0. 让当前终端加载 PATH"
echo "   source ~/.bashrc"
echo ""
echo "1. 登录 GitHub Copilot（设备码方式，在浏览器打开 https://github.com/login/device 输入码）"
echo "   copilot-api auth login --provider copilot --proxy-env"
echo ""
echo "2. 启动 Copilot API，并保持该终端运行（建议放在 tmux 里）"
echo "   tmux new -s copilot"
echo "   copilot-api start --proxy-env"
echo ""
echo "3. 新开终端，查看可用模型"
echo "   export NO_PROXY=127.0.0.1,localhost"
echo "   curl http://127.0.0.1:4141/models"
echo ""
if [ "$MODEL" = "REPLACE_WITH_MODEL_ID" ]; then
echo "4. 把配置里的占位模型名换成 /models 返回的真实 id："
echo "   sed -i 's/REPLACE_WITH_MODEL_ID/真实模型id/g' ~/.claude/settings.json"
echo ""
echo "5. 启动 Claude Code"
else
echo "4. 启动 Claude Code（当前配置的模型：$MODEL，若 /models 中没有请按需修改）"
fi
echo "   export NO_PROXY=127.0.0.1,localhost"
echo "   claude"
echo ""
echo "如果 4141 端口被其他用户占用，请改用 --port 指定其他端口，并同步修改 settings.json 中的 ANTHROPIC_BASE_URL。"

