#!/usr/bin/env bash
set -ex

designate-manage --config-file /etc/designate/designate.conf --config-file /etc/designate/designate.conf.d/secrets.conf database sync

{{ include "utils.script.job_finished_hook" . }}
