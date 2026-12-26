# squarebox as a Docker Sandboxes (sbx) workload. Experimental: see README.md.
ARG SQUAREBOX_IMAGE=ghcr.io/squarewavesystems/squarebox:latest
FROM ${SQUAREBOX_IMAGE}

# sbx requires a non-root `agent` account with UID 1000 and home /home/agent.
# Rename squarebox's dev user instead of adding a second account with the same
# UID. The /home/dev link keeps absolute paths in the image working.
USER root
RUN set -eu; \
	groupmod -n agent dev; \
	usermod -l agent -d /home/agent -m dev; \
	ln -s /home/agent /home/dev; \
	sed -i -e 's/^dev ALL=/agent ALL=/' -e 's/^Defaults:dev /Defaults:agent /' /etc/sudoers.d/dev; \
	mv /etc/sudoers.d/dev /etc/sudoers.d/agent; \
	visudo -cf /etc/sudoers.d/agent; \
	install -d -o agent -g agent /home/agent/workspace /workspace; \
	install -o agent -g agent -m 0644 /dev/null /etc/sandbox-persistent.sh

# squarebox's entrypoint remaps UIDs for bind mounts and drops root. sbx does
# neither, so launch the shell directly. sbx mounts the project at its host
# path; /workspace stays on the sandbox's own disk and holds the tool Selection.
ENV HOME=/home/agent \
	SQUAREBOX_MANAGED_HOME=/home/agent \
	BASH_ENV=/etc/sandbox-persistent.sh \
	CLAUDE_ENV_FILE=/etc/sandbox-persistent.sh
USER agent
WORKDIR /home/agent/workspace
ENTRYPOINT ["/bin/bash"]
CMD []
