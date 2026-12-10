# Woodwolf ERPNext - custom production image
# Base: official ERPNext image, pinned. ERPNext v16.63.0 inside it.
# Extra apps are pinned to mutually compatible stable releases (verified
# 2026-12-10 via git ls-remote against each official repo):
#   ERPNext     v16.63.0  (in the base image; Frappe inside is the
#                          matching v16.6x line, HRMS 16.60 needs Frappe
#                          16.60 or later, satisfied)
#   HRMS        v16.60.3  (branch/tag v16.60.3, latest v16.60 patch)
#   CRM         v1.92.0   (latest on the v1 line the site tracks; the
#                          site's own updater offers v1.92.0, not the
#                          v16 line. v16.8.0 exists on the new numbering,
#                          but the site is on the v1 line, so stay on it.
#                          Verified 2026-12-10: newest v1 tag is v1.92.0)
#   Helpdesk    v16.3.0   (v16 line, NOT the default develop branch)
#   Wiki        v3.7.0    (version-3 line, the v16-compatible Wiki line;
#                          Wiki has no version-16 branch or v16 tag)
#   Payments    REMOVED 2026-12-10 (Flow Tool fix, see FLOW-TOOL-FIX-16.63.md):
#                          was v16.0.2. The live site never had Payments
#                          installed (old image had no payments, README
#                          records ERPNext does not require it, and
#                          ERPNext 16.63.0 pyproject lists no payments
#                          dependency), and it was the only missing app,
#                          so create-site installed it BEFORE bench migrate,
#                          triggering the Flow Tool crash. Removing it
#                          removes the trigger. It can be installed later,
#                          after migrate, with bench install-app payments.
#   Telephony   develop   (no tags; mandatory dependency of Helpdesk,
#                          must be installed on the site before Helpdesk)
FROM frappe/erpnext:v16.63.0

# Build-time proxy args. This VM reaches the internet through a proxy, and
# the Docker daemon cannot fetch anything itself, so the build container
# needs the proxy for git/pip/npm in bench get-app and bench build. These
# are ARG only, never ENV, so they are not persisted into the final image.
# Pass them with: docker build --build-arg http_proxy="$http_proxy"
# --build-arg https_proxy="$https_proxy" --build-arg no_proxy="$no_proxy" ...
ARG http_proxy
ARG https_proxy
ARG no_proxy
ARG HTTP_PROXY
ARG HTTPS_PROXY
ARG NO_PROXY

USER frappe
WORKDIR /home/frappe/frappe-bench

RUN mkdir -p sites \
    && printf '{\n  "socketio_port": 9000\n}\n' > sites/common_site_config.json \
    && printf 'frappe\nerpnext\n' > sites/apps.txt

# Fetch each extra app only if it is not already in the base image, so a
# rebuild stays idempotent if Frappe later bundles one of them.
RUN if [ ! -d apps/hrms ]; then bench get-app https://github.com/frappe/hrms --branch v16.60.3 --skip-assets; fi \
    && if [ ! -d apps/telephony ]; then bench get-app https://github.com/frappe/telephony --branch develop --skip-assets; fi \
    && if [ ! -d apps/helpdesk ]; then bench get-app https://github.com/frappe/helpdesk --branch v16.3.0 --skip-assets; fi \
    && if [ ! -d apps/crm ]; then bench get-app https://github.com/frappe/crm --branch v1.92.0 --skip-assets; fi \
    && if [ ! -d apps/wiki ]; then bench get-app https://github.com/frappe/wiki --branch v3.7.0 --skip-assets; fi

RUN ls -1 apps > sites/apps.txt \
    && bench build --apps hrms,telephony,helpdesk,crm,wiki

# Helpdesk and Wiki desk assets symlinks. Same fix as Dockerfile.fixed:
# the frontend serves /assets from the container-local assets dir, and the
# symlinks were missing in the first image, so /helpdesk showed a white
# page and the Wiki icon was missing. Keep them in the image so a fresh
# deploy needs no manual fix.
USER root
RUN mkdir -p /home/frappe/frappe-bench/assets \
    && ln -sfn /home/frappe/frappe-bench/apps/helpdesk/helpdesk/public /home/frappe/frappe-bench/assets/helpdesk \
    && ln -sfn /home/frappe/frappe-bench/apps/wiki/wiki/public /home/frappe/frappe-bench/assets/wiki
USER frappe

# Daily backup script, run by the `backup` compose service.
COPY --chown=frappe:frappe backup.sh /home/frappe/frappe-bench/backup.sh
RUN chmod +x /home/frappe/frappe-bench/backup.sh
