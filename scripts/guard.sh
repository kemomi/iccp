#!/usr/bin/env bash
set -e
PATTERN='vip|paywall|stripe|requireAdmin|tenantId|开通套餐|管理员能加'
if grep -RnEi "$PATTERN" apps/*/src apps/web/app apps/web/components packages/*/src 2>/dev/null; then
  echo "❌ 检测到会员/权限残留代码"; exit 1
fi
echo "✅ 无会员逻辑残留"
