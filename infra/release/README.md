# Service release and recovery

The release job uses this root with the original project bucket, encryption
key and `app.tfstate` lineage. It owns three existing GraphQL operations for
the image, service settings and regional configuration. It can update the
image and settings in place. CI rejects regional changes, new resources,
imports, moves and deletions. The operator manages the Railway project,
service and variable collection in the [parent root](../main.tf)
using separate encrypted local state. Keep the two backends distinct.

The private service module owns no hostname. The [routing operator](../routing/README.md)
keeps its separate state for the existing Railway domain and DNS records.
Read the domain ID from its verified backup when delivering the credential.
Never move the domain or rerun the routing transfer for a release.

## Routine releases

1. Use the repository workflow and a full commit SHA. The Docker Hub
   publisher and public image path stay unchanged. The release reads only
   the scoped Railway credential, project backend credentials and image
   namespace. Administrative credentials belong to the operator.
2. The root compares the scoped token's ID, project, environment, service
   and domain with the independently verified bundle in `RAILWAY_RELEASE`.
   It checks the fixed public hostname and the manifest port. The
   workflow checks the public CNAME and TXT against the refreshed binding.
3. The workflow reviews an encrypted saved plan and applies it serially.
   It then checks the latest successful and active deployment for the exact
   image before probing the HTTPS health path. If a write is
   interrupted, check Railway's image, deployment ID and status against
   state before planning again. Never repeat an ambiguous mutation blindly.

## Runtime configuration

The compute operator owns every runtime variable, including DATABASE_URL.
Use the verified application connection from the [database operator](../database/README.md)
as TF_VAR_database_url and supply all secret values named by the manifest
through TF_VAR_app_secrets. Never log input values. A release does not read
database or application credentials. The database operator retains its
independent recovery state and existing Actions entry.

The delivery bundle includes manifest_sha256, the lowercase SHA-256 of the
exact tracked hosting.json. For a manifest change, first review the compute
plan, verify all environment variables and original resource IDs, then
review the bundle update separately. The transfer check reads the original
connection through TF_VAR_database_url only for the in-memory comparison.
It permits retiring the sensitive output from release state and adopting it
in the private compute snapshot. Never put the connection in a CLI argument.

## Operator recovery

Restore the encrypted project state and independent key following the
[recovery guide](../recovery/README.md). Restore the parent root's local
state separately. For each root run OpenTofu 1.13.0 with `-lockfile=readonly`
at initialization. Use `-parallelism=1` for every plan and apply. Never
save the JSON representation of a plan or print a service environment.

For the parent root, set `TF_VAR_existing` to the verified project,
environment and service IDs. Provide the manifest, current image
and operator credentials from protected storage. Use the operator key as
`TF_VAR_state_passphrase`. Pass `-backend-config="path=$PRIVATE/compute.tfstate"`
to `tofu -chdir=infra init`. The project bucket belongs to the release root
alone. Never use an empty operator state to create a replacement service.
Require all original IDs, environment variables, image, port and DNS records
to match, with no planned resource actions.

For a credential replacement, first verify an independently issued Railway
project token against its operator metadata and the live service using the
`Project-Access-Token` header. The [access root](../access/main.tf) stores
the bundle in one Actions secret. Its separate local state uses
`TF_VAR_operator_key` and a private `access.tfstate` path. Set
`TF_VAR_credential` to the verified JSON in memory. The
[delivery check](../access/review.jq) is for a first delivery only. Confirm
that the destination is absent and all other secret metadata is unchanged.
A replacement needs separate review of the existing state, original token ID
and proposed value. Keep the working credential until a new release and
independent restore pass.

## Transfer evidence

The one-time transfer used [a separate gate](transfer.jq). Its independent
snapshot contained the original address-to-ID map, provider import IDs,
deployed image and outputs. Review both plans with that same snapshot.
The release phase only forgets the three administrative records with
`destroy = false`. The adoption phase imports the existing resources without
provider changes. Check all values against the encrypted backup, then
require both roots to plan without changes. Never run the transfer during
a routine release. If either phase is interrupted, check both states and
the live IDs before resuming.

After an image deployment the operator's local snapshot can still show the
previous image. Review an encrypted refresh-only plan against the exact
successful image and active revision. Accept only an image refresh on the
existing service and its matching output. Back up and restore the resulting
snapshot independently. Confirm that a fresh plan proposes no changes.
