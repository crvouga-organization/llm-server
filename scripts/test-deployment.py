"""Check deployment readback against stale, failed and mismatched releases."""

import copy
import runpy
from pathlib import Path

deployed = runpy.run_path(str(Path(__file__).with_name("verify-deployment.py")))["deployed"]
target = {"service_id": "web", "environment_id": "production"}
image = "docker.io/user/web:expected"
deployment = {"id": "new", "status": "SUCCESS", "meta": {"image": image}}
instance = {
    "serviceId": "web",
    "environmentId": "production",
    "source": {"image": image},
    "latestDeployment": deployment,
    "activeDeployments": [dict(deployment, meta={"image": image})],
}
assert deployed(instance, target, image)
for path, value in [
    (("source", "image"), "old"),
    (("activeDeployments",), []),
    (("activeDeployments", 0, "id"), "old"),
    (("activeDeployments", 0, "meta", "image"), "old"),
    (("latestDeployment", "meta", "image"), "old"),
    (("latestDeployment", "status"), "DEPLOYING"),
    (("latestDeployment",), None),
]:
    bad = copy.deepcopy(instance)
    node = bad
    for key in path[:-1]:
        node = node[key]
    node[path[-1]] = value
    assert not deployed(bad, target, image)
for bad in [
    dict(instance, environmentId="staging"),
    dict(instance, serviceId="other"),
    dict(instance, latestDeployment=dict(deployment, status="FAILED")),
]:
    try:
        deployed(bad, target, image)
    except ValueError:
        continue
    raise AssertionError("Invalid release was not rejected")
print("Deployment readback tests passed.")
