---
name: monitoring
description: VictoriaMetrics monitoring stack on the `monitoring` branch (not on main) - VMSingle, VLSingle, vmagent, vlagent, vmalert, Alertmanager, Grafana dashboards, VMRule and scrape targets. Use when working on the monitoring branch, adding or editing a VMRule, log alert, dashboard or scrape target.
---

`main` is the pilot seat: the monitoring stack was removed from `main` and the cluster on 2026-12-12 because oliver lacked RAM. The manifests live on the `monitoring` branch; this file describes that branch. Until it comes back, the only alerting on `main` is the Flux `Alert` to Matrix (`flux-system/matrix`).

One `victoria-metrics-k8s-stack` release (`victoria-metrics`) runs the VictoriaMetrics operator, which manages VMSingle (metrics, 90d) and VLSingle (logs, 14d, both on `local-path-oliver`), plus vmagent, vlagent, vmalert and Alertmanager as CRs. Grafana is the chart's subchart at `grafana.neffi.fr` on `private`. It has no database: dashboards and datasources come from ConfigMaps (the chart's sync Job fetches the upstream ones and its rules at deploy time), so anything changed in the UI is lost on restart. Own dashboards are JSON files in `victoria-metrics/config/dashboards/`, each with a `configMapGenerator` entry labelled `grafana_dashboard: "1"` (datasource uid `VictoriaMetrics`).

New scrape targets are `VMServiceScrape`/`VMPodScrape` objects. They live in `victoria-metrics/config` (Kustomization `victoria-metrics-config`), each in its target's namespace, so no app's Kustomization depends on the stack's CRDs. A metrics endpoint reachable through a `public` route needs a bearer token (Forgejo, continuwuity: ESO `Password` generator, Secret read by both the app and the scrape). The operator would convert prometheus-operator `ServiceMonitor`s, but their CRDs aren't installed, so chart `serviceMonitor` toggles don't work there.

Alertmanager posts to Matrix through `matrix-alertmanager-receiver` (the `@alerts` bot, same room and token as the Flux `Alert`). `Watchdog`, `InfoInhibitor` and `severity=info` go to a blackhole receiver. Disable a noisy default rule with `defaultRules.rules.<AlertName>.enabled: false`.

Homelab-specific alerts (Flux, ESO, cert-manager, kopiur, cnpg backups, disk usage and read-only mounts) are the `homelab` VMRule in `victoria-metrics/config/rules.yaml`; they replaced the old `cluster-check` and `disk-check` CronJobs. Controller metrics name the object's namespace `exported_namespace`: rules copy it to `namespace` with `label_replace`, since the Matrix message shows `namespace`.

Log alerts are groups with `type: vlogs` in the same VMRule: vmalert sends them through the internal VMAuth to vlsingle and appends `_time:<group interval>` itself, so the expr has no time filter. The expr must end in `stats` + `filter`; `rename` dotted fields (`kubernetes.pod_name`) before they become labels.

Control-plane metrics are deliberately cut (oliver ran out of RAM at 238k series, 2026-12-12): `kubeApiServer.enabled: false` (also drops its rule groups and dashboard), and the kubelet `/metrics` scrape keeps only kubelet's own families, because k3s serves its whole process registry there. Grafana's self-scrape is off too. Query series counts with `/api/v1/status/tsdb`, never with `count by (__name__)` over all series: that query OOM-killed vmsingle.
