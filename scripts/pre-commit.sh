#!/usr/bin/env bash
set -e
P='ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{60,}|sk-[A-Za-z0-9]{32,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----'
if git diff --cached --name-only | grep -qx '\.env'; then echo "❌ .env 禁止提交"; exit 1; fi
if git diff --cached -U0 | grep -E '^\+' | grep -Eq "$P"; then echo "❌ 疑似密钥，提交已阻止"; exit 1; fi
echo "✅ 密钥检查通过"
