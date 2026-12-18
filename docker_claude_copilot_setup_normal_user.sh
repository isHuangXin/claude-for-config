#!/bin/bash
set -euo pipefail

NODE_DIR="$HOME/node"
NPM_REGISTRY="https://registry.npmmirror.com"
NODE_MIRROR="${NPM_REGISTRY}/-/binary/node"

# 模型名：可通过环境变量传入，例如 MODEL=xxx bash 本脚本
MODEL="${MODEL:-gemini-4-neon}"

# 设置 SKIP_INSTALL=1 可跳过 [1/4] 和 [2/4]，只重写配置
SKIP_INSTALL="${SKIP_INSTALL:-0}"

export PATH="$NODE_DIR/bin:$PATH"

if [ "$SKIP_INSTALL" != "1" ]; then
    echo "=== [1/4] 安装/更新最新 Node.js（用户目录，走 npmmirror，无需 root）==="
    NODE_VERSION="${NODE_VERSION:-$(curl -fsSL "$NODE_MIRROR/index.json" \
        | grep -oE '"version":"v[0-9]+\.[0-9]+\.[0-9]+"[^}]*"lts":"[^"]+"' \
        | sed -n '1s/^"version":"\([^"]*\)".*/\1/p')}"
    : "${NODE_VERSION:?获取最新 Node.js 版本失败}"

    if [ "$("$NODE_DIR/bin/node" -v 2>/dev/null || true)" != "$NODE_VERSION" ]; then
        case "$(uname -m)" in
            x86_64)  ARCH="x64" ;;
            aarch64) ARCH="arm64" ;;
            *) echo "不支持的架构：$(uname -m)" >&2; exit 1 ;;
        esac

        TARBALL="node-${NODE_VERSION}-linux-${ARCH}.tar.gz"
        URL="${NODE_MIRROR}/${NODE_VERSION}/${TARBALL}"
        TMP_DIR="$(mktemp -d)"
        trap 'rm -rf "${TMP_DIR:-}"' EXIT

        echo "下载：$URL"
        curl -fsSL --max-time 300 -o "$TMP_DIR/$TARBALL" "$URL"

        tar -xzf "$TMP_DIR/$TARBALL" -C "$TMP_DIR"
        rm -rf "$NODE_DIR"
        mv "$TMP_DIR/node-${NODE_VERSION}-linux-${ARCH}" "$NODE_DIR"

        if ! grep -q 'HOME/node/bin' "$HOME/.bashrc" 2>/dev/null; then
            echo 'export PATH="$HOME/node/bin:$PATH"' >> "$HOME/.bashrc"
        fi
    fi

    echo "Node.js version: $(node -v)"

    echo ""
    echo "=== [2/4] 更新最新 npm、Claude Code CLI 和 Copilot API Proxy ==="
    npm config set registry "$NPM_REGISTRY"
    npm install -g npm@latest
    echo "npm version: $(npm -v)"
    npm uninstall -g copilot-api || true
    npm install -g @jeffreycao/copilot-api@latest --force
    npm install -g --allow-scripts=@anthropic-ai/claude-code @anthropic-ai/claude-code@latest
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
let settings = {};

if (exists) {
    const timestamp = new Date().toISOString().replace(/[:.]/g, "-");
    const backupPath = `${settingsPath}.bak.${timestamp}`;
    fs.copyFileSync(settingsPath, backupPath, fs.constants.COPYFILE_EXCL);
    console.log(`原配置已备份至：${backupPath}`);
    try {
        const parsed = JSON.parse(fs.readFileSync(settingsPath, "utf8"));
        if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
            settings = parsed;
        }
    } catch {
        console.warn("现有 settings.json 格式损坏，将使用全新配置覆盖。");
    }
}

const existingEnv = (settings.env && typeof settings.env === "object" && !Array.isArray(settings.env))
    ? settings.env
    : {};

const model = process.env.MODEL;
settings.env = {
    ...existingEnv,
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
echo "4. 启动 Claude Code（当前配置的模型：$MODEL，若 /models 中没有请按需修改）"
echo "   export NO_PROXY=127.0.0.1,localhost"
echo "   claude"
echo ""
echo "如果 4141 端口被其他用户占用，请改用 --port 指定其他端口，并同步修改 settings.json 中的ANTHROPIC_BASE_URL。"