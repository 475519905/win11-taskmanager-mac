#!/bin/zsh
# 首次运行：创建虚拟环境并安装依赖，然后启动
cd "${0:A:h}"
if [ ! -x .venv/bin/python ]; then
  uv venv --python 3.12 .venv && uv pip install --python .venv/bin/python pywebview psutil pyobjc-framework-Cocoa
fi
exec ./.venv/bin/python app.py "$@"
