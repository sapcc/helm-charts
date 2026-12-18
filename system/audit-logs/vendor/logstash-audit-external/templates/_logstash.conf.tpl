input {
{{- if .Values.syslog.enabled }}
  udp {
    id => "input_udp"
    port  => {{.Values.input_syslog_port}}
    type => syslog
  }
  tcp {
    id => "input_tcp"
    port  => {{.Values.input_syslog_port}}
    type => syslog
  }
{{- end }}
{{- if .Values.http.enabled }}
  http {
    id => "input_http"
    port  => {{.Values.input_http_port}}
    tags => ["audit"]
    user => '${AUDIT_HTTP_USER}'
    password => '${AUDIT_HTTP_PWD}'
{{ if ne .Values.global.clusterType "scaleout" -}}
    ssl_enabled => true
    ssl_certificate => '/tls-secret/tls.crt'
    ssl_key => '/usr/share/logstash/config/tls.key'
    ssl_supported_protocols => ['TLSv1.2', 'TLSv1.3']
    threads => 12
{{- end }}
  }
{{- end }}
{{- if .Values.mtls.enabled }}
  http {
    id => "input_mtls"
    port  => {{.Values.input_mtls_port}}
    tags => ["kube-api"]
    ssl_enabled => true
    ssl_certificate => '/tls-secret/tls.crt'
    ssl_key => '/usr/share/logstash/config/tls.key'
    ssl_supported_protocols => ['TLSv1.2', 'TLSv1.3']
    threads => 12
  }
{{- end }}
{{- if .Values.beats.enabled }}
  beats {
    id => "input_beats"
    port => {{ .Values.beats.port }}
    tags => ["audit"]
  }
{{- if .Values.beats.tls.enabled }}
  beats {
    id => "input_beats_tls"
    port => {{ .Values.beats.tls.port }}
    tags => ["audit"]
    ssl_enabled => true
    ssl_certificate => '/beats-tls/tls.crt'
    ssl_key => '/beats-tls/tls.key'
    ssl_supported_protocols => ['TLSv1.2', 'TLSv1.3']
  }
{{- end }}
{{- end }}
}

filter {
{{- if .Values.syslog.enabled }}
 if  [type] == "syslog" {
   mutate {
     copy => { "host" => "hostname"}
   }

   dns {
     reverse => [ "hostname" ]
     action => "replace"
     hit_cache_size => "2000"
     hit_cache_ttl => "2678600"
     failed_cache_size => "500"
     failed_cache_ttl => "3600"
   }
    grok {
      match => {
        "message" => [
                      "<%{NONNEGINT:syslog_pri}>: %{SYSLOGCISCOTIMESTAMP:syslog_timestamp}: %{SYSLOGCISCOSTRING}: %{GREEDYDATA:syslog_message}",
                      "<%{NONNEGINT:syslog_pri}>%{SYSLOGTIMESTAMP:syslog_timestamp} %{SYSLOGHOST:syslog_hostname} %{SYSLOGPROG:syslog_process}: %{SYSLOGCISCOSTRING}: %{GREEDYDATA:syslog_message}",
                      "<%{NONNEGINT:syslog_pri}>(?:%{SYSLOGTIMESTAMP:syslog_timestamp}|%{TIMESTAMP_ISO8601:syslog_timestamp}) %{SYSLOGHOST:syslog_hostname} Severity: (?<syslog_severity>\w+), Category: (?<syslog_category>\w+), MessageID: (?<syslog_messageid>\w+), Message: %{GREEDYDATA:syslog_message}",
                      "<%{NONNEGINT:syslog_pri}>%{SYSLOGTIMESTAMP:syslog_timestamp} %{SYSLOGHOST:syslog_hostname} %{SYSLOGPROG:syslog_process}: %{GREEDYDATA:syslog_message}",
                      "<%{NONNEGINT:syslog_pri}>%{PROG:syslog_process}\[%{POSINT:pid}\]: %{GREEDYDATA:syslog_message}",
                      "<%{NONNEGINT:syslog_pri}>Severity: (?<syslog_severity>\w+), Category: (?<syslog_category>\w+), MessageID: (?<syslog_messageid>\w+), Message: %{GREEDYDATA:syslog_message}",
                      "<%{NONNEGINT:syslog_pri}>%{GREEDYDATA:syslog_message}"
                      ]
                }
      break_on_match => "true"
      overwrite => ["message"]
      patterns_dir => ["/audit-etc/*.grok"]
      tag_on_failure => ["_syslog_grok_failure"]
    }

    syslog_pri { }

  if [hostname] =~ "^node\d{2,3}r" {
    # grok {
    #   match => {
    #     "message" => [
    #                     "Alert Text: (?<alert_text>.*\n)",
    #                     "Type of Alert: (?<alert_type>.*\n)"
    #     ]
    #   }
    # }
    mutate {
      replace => { "type" => "audit" }
      add_field => { "[sap][cc][audit][source]" => "remoteboard"}
    }
  }

# Set source for ucs central instances
  if [host] == "10.46.22.24" or [host] == "10.67.75.240" {
    mutate {
      replace => { "type" => "audit" }
      add_field => { "[sap][cc][audit][source]" => "ucsc" }
    }
  }

# Change type of audit relevant UCSM syslogs to "audit"
  if [syslogcisco_facility] {
    if [syslogcisco_facility] == "%UCSM"  and [syslogcisco_code] == "AUDIT" or [syslogcisco_facility] == "%USER" and [syslogcisco_code] == "SYSTEM_MSG" {
      mutate {
        replace => { "type" => "audit" }
        add_field => { "[sap][cc][audit][source]" => "ucsm" }
      }
    }
  }

# Change type of audit relevant HSM syslogs
  if [syslog_hostname] and [syslog_hostname] =~ /hsm/ {
    mutate {
        replace => { "type" => "audit" }
        add_field => { "[sap][cc][audit][source]" => "hsm" }
    }
  }
  if [hostname] and [hostname] =~ /hsm/ {
    mutate {
        replace => { "type" => "audit" }
        add_field => { "[sap][cc][audit][source]" => "hsm" }
    }
  }
  if [type] == "syslog" {
    mutate {
      add_tag => ["dropped_syslog"]
    }
  }
 }
 {{- end }}
 {{- if eq .Values.global.clusterType "metal" }}
    if  [type] == "bigiplogs" {
           grok {
         tag_on_failure => ["bigiplogs_grok_parse-failure", "grok"]
         tag_on_timeout => ["_groktimeout"]
         patterns_dir => ["/audit-etc/*.grok"]
         timeout_millis => [15000]
                   match => { "message" => "%{SYSLOG5424PRI}%{NONNEGINT:syslog_version} +(?:%{TIMESTAMP_ISO8601:timestamp}|-) +(?:%{HOSTNAME:syslog_host}|-) +(?:%{WORD:syslog_level}|-) +(?:%{WORD:syslog_proc}|-) +(?:%{WORD:syslog_msgid}|-) +(?:%{SYSLOG5424SD:syslog_sd}|-|) +%{GREEDYDATA:syslog_msg}" }
                   overwrite => [ "message" ]
                   }
           }
    if [type] == "alert" {
       json {
         source => "message"
       }
       if "_jsonparsefailure" not in [tags] {
         split {
           field => "alerts"
         }
         mutate {
             remove_field => ["message"]
         }
       }
    }
    if [type] == "deployment" {
       json {
         source => "message"
       }
       if "_jsonparsefailure" not in [tags] {
         split {
           field => "helm-release"
         }
         mutate {
             remove_field => ["message"]
         }
       }
    }
{{- end }}
    if [type] == "audit" or "audit" in [tags] {

      mutate{
        {{ if .Values.global.cluster -}}
          add_field => { "[sap][cc][cluster]" => "{{ .Values.global.cluster }}"}
        {{ end -}}
        {{ if .Values.global.region -}}
          add_field => { "[sap][cc][region]" => "{{ .Values.global.region }}"}
        {{ end -}}
      }

      if "awx" in [logger_name] {
        mutate {
          add_field => { "[sap][cc][audit][source]"  => "awx" }
          remove_field => [ "[event_data][artifact_data]", "[event_data][changed]", "[event_data][dark]",
                            "[event_data][failures]", "[event_data][ignored]", "[event_data][ok]",
                            "[event_data][processed]", "[event_data][res]", "[event_data][rescued]",
                            "[event_data][skipped]" ]
        }
      }

      if [event][details][serviceProvider] {
        mutate {
            add_field => { "[sap][cc][audit][source]" => "%{[event][details][serviceProvider]}" }
        }
      }

      if [sap][cc][audit][source] == "keystone-api" or  [sap][cc][audit][source] == "keystone-global-api" {
        if [user] and ![user][name] {
            mutate {
              rename => { "[user]" => "[user][name]" }
          }
        }
      }
    }
    if ("kube-api" in [tags]) {
            split {
              field => "items"
          }

          if [items][annotations][shoot.gardener.cloud/name] {
            grok {
              match => { "[items][annotations][shoot.gardener.cloud/name]" => "(?<sap.cc.region>[^-]+-[^-]+-[^-]+)$" }
            }
          }

          mutate {
            add_field => { "[sap][cc][cluster]" => "%{[items][annotations][shoot.gardener.cloud/name]}"}
            add_field => { "[sap][cc][audit][source]" => "kube-api"}
            add_field => { "[sap][cc][audit][gardener_seed]" => "%{[items][annotations][seed.gardener.cloud/name]}"}
          }
          # ---- flatten items ----
          ruby {
                 code => '
                      event.get("items").each { |k, v|
                          event.set(k,v)
                          }
                          event.remove("items")
                '
         }

          # ---- remove managedFields entirely (contains dot-only keys that ES rejects) ----
          # Must be AFTER items flatten so the field paths are correct
          mutate {
            remove_field => [
              "[requestObject][metadata][managedFields]",
              "[responseObject][metadata][managedFields]"
            ]
          }

          # ---- never store admission patches ----
          # A mutating webhook's patch can contain the values it injected, independently of
          # the resource bodies. Remove the patch annotations from every event, and keep the
          # routing, authorization and mutation-summary annotations. This alone doesn't mark
          # the event: webhooks routinely patch ordinary objects such as shoots.
          ruby {
            code => '
              annotations = event.get("annotations")
              if annotations.is_a?(Hash)
                removed = annotations.keys.select { |key| key.start_with?("patch.webhook.admission.k8s.io/") }
                unless removed.empty?
                  removed.each { |key| annotations.delete(key) }
                  event.set("annotations", annotations)
                  event.set("[@metadata][admission_patch_removed]", true)
                end
              end
            '
          }

          # ---- never store credentials, whatever the audit policy logs ----
          # Remove every body that can hold a credential and mark the event, so a policy
          # that logs them can be found without storing the data:
          # - Secrets, InternalSecrets and BMCSecrets: the response, the request (except a
          #   delete's DeleteOptions) and admission patches, which can carry injected values.
          # - TokenReviews: both bodies; the request holds the token under review.
          # - The token, adminkubeconfig and viewerkubeconfig subresources: the response,
          #   which holds the issued credential. Their request (audiences, expiration) is kept.
          if [objectRef][resource] in ["secrets", "internalsecrets", "bmcsecrets"] {
            if [requestObject] and [verb] not in ["delete", "deletecollection"] {
              mutate {
                remove_field => ["requestObject"]
                replace => { "[@metadata][credential_body_removed]" => "true" }
              }
            }
            if [responseObject] or [@metadata][admission_patch_removed] {
              mutate {
                remove_field => ["responseObject"]
                replace => { "[@metadata][credential_body_removed]" => "true" }
              }
            }
          } else if [objectRef][resource] == "tokenreviews" {
            if [requestObject] or [responseObject] or [@metadata][admission_patch_removed] {
              mutate {
                remove_field => ["requestObject", "responseObject"]
                replace => { "[@metadata][credential_body_removed]" => "true" }
              }
            }
          } else if [objectRef][subresource] in ["token", "adminkubeconfig", "viewerkubeconfig"] and [responseObject] {
            mutate {
              remove_field => ["responseObject"]
              replace => { "[@metadata][credential_body_removed]" => "true" }
            }
          }
          if [@metadata][credential_body_removed] {
            # The id makes the exporter count these events
            # (logstash_node_plugin_events_out_total) for the KubeAuditCredentialBodyRemoved alert.
            mutate {
              id => "audit_credential_body_removed"
              replace => { "[sap][cc][audit][credential_body_removed]" => "true" }
            }
            mutate {
              convert => { "[sap][cc][audit][credential_body_removed]" => "boolean" }
            }
          }

          # ---- fix responseObject.status type conflict ----
          # When responseObject is a K8s Status (error response), the "status" field
          # is a string ("Failure"/"Success") which conflicts with the object mapping
          # from Shoot resources where status is a complex object.
          if [responseObject][kind] == "Status" {
            mutate {
              rename => { "[responseObject][status]" => "[responseObject][statusText]" }
            }
          }
          if [responseStatus][status] {
            mutate {
              rename => { "[responseStatus][status]" => "[responseStatus][statusText]" }
            }
          }

          # ---- use API server timestamp for correct event ordering ----
          # requestReceivedTimestamp is when the API server received the request,
          # which is the authoritative "when did this happen" time.
          # Without this, @timestamp reflects batching/forwarding time which
          # causes events from different API servers to appear out of order.
          date {
            match => ["requestReceivedTimestamp", "ISO8601"]
            target => "@timestamp"
            tag_on_failure => ["_dateparsefailure_requestReceivedTimestamp"]
          }
        }
      }


output {
  if [sap][cc][audit][source] == "awx" {
    http {
      id => "output_awx"
      ssl_certificate_authorities => ["/usr/share/logstash/config/ca.pem"]
      url => "https://{{ .Values.global.forwarding.audit_awx.host }}"
      format => "json"
      http_method => "post"
    }
    tcp {
      id => "output_awx_tcp"
      host => "logs-collector-external.eu-de-1.cloud.sap"
      port => 514
      codec => line {
        format => "%{message} forwarded_by=logstash-audit-external"
      }
    }
  } else if [sap][cc][audit][source] == "flatcar" {
    http {
      id => "output_flatcar"
      ssl_certificate_authorities => ["/usr/share/logstash/config/ca.pem"]
      url => "https://{{ .Values.global.forwarding.audit_auditbeat.host }}"
      format => "json"
      http_method => "post"
    }
    tcp {
      id => "output_flatcar_tcp"
      host => "logs-collector-external.eu-de-1.cloud.sap"
      port => 514
      codec => line {
        format => "%{message} forwarded_by=logstash-audit-external"
      }
    }
  } else if [type] == "audit" or "audit" in [tags] {
    http {
      id => "output_else_audit"
      ssl_certificate_authorities => ["/usr/share/logstash/config/ca.pem"]
      url => "https://{{ .Values.global.forwarding.audit.host }}"
      format => "json"
      http_method => "post"
    }
    tcp {
      id => "output_else_audit_tcp"
      host => "logs-collector-external.eu-de-1.cloud.sap"
      port => 514
      codec => line {
        format => "%{message} forwarded_by=logstash-audit-external"
      }
    }
  } else if [type] == "kube-api" or "kube-api" in [tags] {
    http {
      id => "output_kube-api"
      ssl_certificate_authorities => ["/usr/share/logstash/config/ca.pem"]
      url => "https://{{ .Values.global.forwarding.audit.host }}"
      format => "json"
      http_method => "post"
    }
    tcp {
      id => "output_kube-api_tcp"
      host => "logs-collector-external.eu-de-1.cloud.sap"
      port => 514
      codec => line {
        format => "%{message} forwarded_by=logstash-audit-external"
      }
    }
  } else if "dropped_syslog" in [tags] {
    file {
      id => "output_dropped_syslog"
      path => "/dev/stdout"
      codec => json_lines
    }
    tcp {
      id => "output_dropped_syslog_tcp"
      host => "logs-collector-external.eu-de-1.cloud.sap"
      port => 514
      codec => line {
        format => "%{message} forwarded_by=logstash-audit-external"
      }
    }
  }
}
