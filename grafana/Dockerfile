FROM grafana/grafana:11.4.0

USER root

COPY provisioning /etc/grafana/provisioning
COPY dashboards /var/lib/grafana/dashboards

RUN chown -R grafana:root /etc/grafana/provisioning /var/lib/grafana/dashboards

USER grafana

ENV GF_SECURITY_ADMIN_USER=admin
ENV GF_SECURITY_ADMIN_PASSWORD=admin
ENV GF_USERS_ALLOW_SIGN_UP=false

EXPOSE 3001
