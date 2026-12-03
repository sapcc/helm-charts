# Managed by Helm. mod_wsgi cannot load a module path (e.g.
# designate.wsgi.api:application) directly like gunicorn/uWSGI, so this thin
# wrapper exposes the module's `application` callable. Replaces the
# designate-api-wsgi script removed upstream in 2025.2.
from designate.wsgi.api import application
