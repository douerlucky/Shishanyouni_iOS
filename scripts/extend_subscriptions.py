#!/usr/bin/env python3
"""
给所有当前有效的付费订阅用户批量延长续期日期（服务故障补偿）。

用法：
  pip3 install pyjwt cryptography requests

  # 1) 提交延长请求（月度 + 六个月各一次）
  python3 scripts/extend_subscriptions.py extend

  # 2) 过一段时间查看处理结果（用第 1 步打印出来的 requestIdentifier）
  python3 scripts/extend_subscriptions.py status <productId> <requestIdentifier>

需要先设置环境变量（来自 App Store Connect → 用户和访问 → 集成 → App 内购买项目）：
  export ASC_ISSUER_ID="xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
  export ASC_KEY_ID="ABC123DEFG"
  export ASC_KEY_PATH="$HOME/keys/SubscriptionKey_ABC123DEFG.p8"
可选：
  export ASC_ENV=sandbox      # 先在沙盒环境试，默认 production
  export EXTEND_DAYS=14

注意：提交后不可撤销；每个订阅 365 天内最多被延长 2 次。
"""
import os
import sys
import time
import uuid

import jwt
import requests

BUNDLE_ID = "cn.edu.hzau.shishanyouni"
PRODUCT_IDS = [
    "com.shishanyouni.vip.month_vip",
    "com.shishanyouni.vip.six_month_vip",
]
REASON_SERVICE_ISSUE = 3  # 3 = 服务问题或中断

HOSTS = {
    "production": "https://api.storekit.itunes.apple.com",
    "sandbox": "https://api.storekit-sandbox.itunes.apple.com",
}


def env(name):
    value = os.environ.get(name)
    if not value:
        sys.exit(f"缺少环境变量 {name}，见脚本顶部说明")
    return value


def make_token():
    with open(os.path.expanduser(env("ASC_KEY_PATH"))) as f:
        private_key = f.read()
    now = int(time.time())
    return jwt.encode(
        {
            "iss": env("ASC_ISSUER_ID"),
            "iat": now,
            "exp": now + 20 * 60,
            "aud": "appstoreconnect-v1",
            "bid": BUNDLE_ID,
        },
        private_key,
        algorithm="ES256",
        headers={"kid": env("ASC_KEY_ID"), "typ": "JWT"},
    )


def base_url():
    name = os.environ.get("ASC_ENV", "production")
    if name not in HOSTS:
        sys.exit("ASC_ENV 只能是 production 或 sandbox")
    return HOSTS[name], name


def extend():
    days = int(os.environ.get("EXTEND_DAYS", "14"))
    host, env_name = base_url()
    print(f"环境：{env_name}，每个订阅延长 {days} 天")
    if input("确认提交？提交后无法撤销 (输入 yes)：").strip() != "yes":
        sys.exit("已取消")

    headers = {"Authorization": f"Bearer {make_token()}"}
    for product_id in PRODUCT_IDS:
        request_id = str(uuid.uuid4())
        resp = requests.post(
            f"{host}/inApps/v1/subscriptions/extend/mass",
            headers=headers,
            json={
                "requestIdentifier": request_id,
                "productId": product_id,
                "extendByDays": days,
                "extendReasonCode": REASON_SERVICE_ISSUE,
            },
            timeout=30,
        )
        print(f"\n{product_id}\n  HTTP {resp.status_code}  {resp.text}")
        if resp.ok:
            print(f"  查询进度：python3 scripts/extend_subscriptions.py status {product_id} {request_id}")


def status(product_id, request_id):
    host, _ = base_url()
    resp = requests.get(
        f"{host}/inApps/v1/subscriptions/extend/mass/{product_id}/{request_id}",
        headers={"Authorization": f"Bearer {make_token()}"},
        timeout=30,
    )
    print(f"HTTP {resp.status_code}  {resp.text}")


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "extend":
        extend()
    elif len(sys.argv) == 4 and sys.argv[1] == "status":
        status(sys.argv[2], sys.argv[3])
    else:
        print(__doc__)
