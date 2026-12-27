"""Confirm the active image before probing the site. Never print Railway metadata."""

import http.client
import json
import os
import sys
import time


QUERY = """query Verify($sid: String!, $eid: String!) {
  serviceInstance(serviceId: $sid, environmentId: $eid) {
    serviceId environmentId source { image }
    latestDeployment { id status meta }
    activeDeployments { id status meta }
  }
}"""


def deployed(instance, target, image):
    if (instance["serviceId"] != target["service_id"] or
            instance["environmentId"] != target["environment_id"]):
        raise ValueError("Unexpected service")
    latest = instance.get("latestDeployment")
    if not latest or (latest.get("meta") or {}).get("image") != image:
        return False
    if latest["status"] in {"FAILED", "CRASHED", "REMOVED", "SKIPPED"}:
        raise ValueError("Unsuccessful deployment")
    return (
        (instance.get("source") or {}).get("image") == image
        and latest["status"] == "SUCCESS"
        and any(
            item["id"] == latest["id"] and item["status"] == "SUCCESS"
            and (item.get("meta") or {}).get("image") == image
            for item in instance["activeDeployments"]
        )
    )


def verify():
    target = json.loads(os.environ["TF_VAR_credential"])
    owner = os.environ["TF_VAR_image_owner"]
    image = f"docker.io/{owner}/llm-server-llm-proxy:{os.environ['TF_VAR_image_tag']}"
    payload = json.dumps({"query": QUERY, "variables": {
        "sid": target["service_id"], "eid": target["environment_id"]
    }})
    for attempt in range(30):
        if attempt:
            time.sleep(10)
        conn = http.client.HTTPSConnection("backboard.railway.app", timeout=15)
        try:
            conn.request("POST", "/graphql/v2", payload, {
                "Content-Type": "application/json",
                "Project-Access-Token": target["token"],
            })
            res = conn.getresponse()
            if res.status in {502, 503, 504}:
                continue
            if res.status != 200:
                sys.exit(f"Railway verification stopped at HTTP {res.status}.")
            data = json.load(res)
            if data.get("errors"):
                sys.exit("Railway could not verify the deployment.")
            if deployed(data["data"]["serviceInstance"], target, image):
                print("The expected revision is active on Railway.")
                return
        finally:
            conn.close()
    sys.exit("The expected revision did not become active.")


if __name__ == "__main__":
    try:
        verify()
    except (KeyError, TypeError, ValueError, AttributeError, OSError, http.client.HTTPException):
        sys.exit("Railway could not confirm the active image.")
