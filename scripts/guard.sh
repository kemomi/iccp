#!/usr/bin/env bash
set -e
PATTERN='vip|paywall|stripe|开通套餐'
if grep -RnEi "$PATTERN" apps/*/src apps/web/app apps/web/components packages/*/src 2>/dev/null; then
  echo "❌ 检测到收费/会员逻辑"; exit 1
fi
echo "✅ 公共行情维持免费；独立库存工作台的私有权限不影响公开功能"
