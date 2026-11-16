-- ════════════════════════════════════════════════════════════════════════════
-- P-09 / G-14 — FHIR export: the chart's door, the required resources, one golden bundle.
-- ════════════════════════════════════════════════════════════════════════════
-- ALLOW + specific DENY + disclosure audit + a field-by-field comparison of the seeded patient's
-- resources against docs/interop/fixtures/golden-bundle.json (embedded below; $golden$ quoted).
--
-- Validation is STRUCTURAL — parse as jsonb, assert required resourceType keys on every entry.
-- NO external validator (no HAPI / no network) is a dependency. Timestamps and the random app-id
-- identifier are excluded from the diff and checked for presence instead: seed.sql writes them as
-- now() - interval and issue_app_id() is random, so their VALUES are not stable across db reset.
-- Provenance ids are gen_random_uuid(), so Provenance is checked structurally, not by id.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(12);

-- Recursive deterministic-field diff. Returns one text line per mismatch, empty = identical.
-- Volatile keys are skipped here and asserted separately below.
CREATE FUNCTION fhir_test_diff(p_actual jsonb, p_expected jsonb, p_path text DEFAULT '$')
RETURNS SETOF text LANGUAGE plpgsql STABLE AS $$
DECLARE
  k text;
  a jsonb;
  e jsonb;
  n int;
  i int;
  volatile text[] := ARRAY['identifier','period','effectiveDateTime','issued','authoredOn',
                            'recorded','lastUpdated','meta','exported_by'];
BEGIN
  IF p_actual IS NULL OR p_expected IS NULL THEN
    RETURN NEXT p_path || ': null(' || (p_actual IS NULL) || ',' || (p_expected IS NULL) || ')';
    RETURN;
  END IF;

  IF jsonb_typeof(p_actual) <> jsonb_typeof(p_expected) THEN
    RETURN NEXT p_path || ': type ' || jsonb_typeof(p_actual) || '<>' || jsonb_typeof(p_expected);
    RETURN;
  END IF;

  IF jsonb_typeof(p_expected) = 'object' THEN
    FOR k, e IN SELECT key, value FROM jsonb_each(p_expected) LOOP
      IF NOT (k = ANY (volatile)) THEN
        IF NOT (p_actual ? k) THEN
          RETURN NEXT p_path || '.' || k || ': missing';
        ELSE
          RETURN QUERY SELECT * FROM fhir_test_diff(p_actual -> k, e, p_path || '.' || k);
        END IF;
      END IF;
    END LOOP;
    FOR k, a IN SELECT key, value FROM jsonb_each(p_actual) LOOP
      IF NOT (k = ANY (volatile)) AND NOT (p_expected ? k) THEN
        RETURN NEXT p_path || '.' || k || ': extra=' || a::text;
      END IF;
    END LOOP;
  ELSIF jsonb_typeof(p_expected) = 'array' THEN
    SELECT jsonb_array_length(p_expected) INTO n;
    IF jsonb_array_length(p_actual) <> n THEN
      RETURN NEXT p_path || ': length ' || jsonb_array_length(p_actual) || '<>' || n;
    ELSE
      FOR i IN 0..n-1 LOOP
        RETURN QUERY SELECT * FROM fhir_test_diff(p_actual -> i, p_expected -> i, p_path || '[' || i || ']');
      END LOOP;
    END IF;
  ELSE
    IF p_actual IS DISTINCT FROM p_expected THEN
      RETURN NEXT p_path || ': ' || p_actual::text || '<>' || p_expected::text;
    END IF;
  END IF;
  RETURN;
END; $$;

-- The golden fixture, embedded as re-serialised JSON (same content as docs/interop/fixtures/golden-bundle.json).
CREATE FUNCTION fhir_test_golden() RETURNS jsonb LANGUAGE sql STABLE AS $$
SELECT $golden$
{
  "note": "Golden fixture: deterministic resource fields only. Timestamp keys (period/effectiveDateTime/issued/authoredOn/recorded/lastUpdated) and random Provenance ids are deliberately omitted; the pgTAP test compares every other field and checks timestamps for presence.",
  "type": "collection",
  "entry": [
    {
      "fullUrl": "Patient/e0000000-0000-0000-0000-0000000000d1",
      "resource": {
        "id": "e0000000-0000-0000-0000-0000000000d1",
        "name": [
          {
            "given": [
              "Dev"
            ],
            "family": "Patient"
          }
        ],
        "gender": "male",
        "birthDate": "1990-04-12",
        "identifier": [
          {
            "value": "WMH-9JSS8YD=",
            "system": "urn:wumi:app-id"
          }
        ],
        "resourceType": "Patient"
      }
    },
    {
      "fullUrl": "Encounter/ec000000-0000-0000-0000-0000000000d1",
      "resource": {
        "id": "ec000000-0000-0000-0000-0000000000d1",
        "note": [
          {
            "text": "Routine check-up. BP mildly elevated; advised lifestyle changes and follow-up in 3 months."
          }
        ],
        "class": {
          "code": "AMB",
          "system": "http://terminology.hl7.org/CodeSystem/v3-ActCode",
          "display": "AMB"
        },
        "status": "finished",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "diagnosis": [
          {
            "condition": {
              "text": "Essential (primary) hypertension",
              "coding": [
                {
                  "code": "I10",
                  "system": "http://hl7.org/fhir/sid/icd-10",
                  "display": "Essential (primary) hypertension"
                }
              ]
            }
          }
        ],
        "reasonCode": [
          {
            "text": "Patient presented for a routine annual check-up."
          }
        ],
        "resourceType": "Encounter"
      }
    },
    {
      "fullUrl": "Encounter/ec000000-0000-0000-0000-0000000000d2",
      "resource": {
        "id": "ec000000-0000-0000-0000-0000000000d2",
        "note": [
          {
            "text": "Follow-up. Fasting glucose improved on metformin. Continue current plan."
          }
        ],
        "class": {
          "code": "AMB",
          "system": "http://terminology.hl7.org/CodeSystem/v3-ActCode",
          "display": "AMB"
        },
        "status": "finished",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "diagnosis": [
          {
            "condition": {
              "text": "Type 2 diabetes mellitus without complications",
              "coding": [
                {
                  "code": "E11.9",
                  "system": "http://hl7.org/fhir/sid/icd-10",
                  "display": "Type 2 diabetes mellitus without complications"
                }
              ]
            }
          }
        ],
        "reasonCode": [
          {
            "text": "Follow-up for blood pressure and glucose review."
          }
        ],
        "resourceType": "Encounter"
      }
    },
    {
      "fullUrl": "Encounter/ec000000-0000-0000-0000-0000000000d3",
      "resource": {
        "id": "ec000000-0000-0000-0000-0000000000d3",
        "note": [
          {
            "text": "Sore throat and mild fever x3 days. Throat mildly injected, no exudate. Advised rest, fluids, symptomatic care; review if not settling."
          }
        ],
        "class": {
          "code": "AMB",
          "system": "http://terminology.hl7.org/CodeSystem/v3-ActCode",
          "display": "AMB"
        },
        "status": "finished",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "diagnosis": [
          {
            "condition": {
              "text": "Acute upper respiratory infection, unspecified",
              "coding": [
                {
                  "code": "J06.9",
                  "system": "http://hl7.org/fhir/sid/icd-10",
                  "display": "Acute upper respiratory infection, unspecified"
                }
              ]
            }
          }
        ],
        "reasonCode": [
          {
            "text": "Presented with sore throat and low-grade fever."
          }
        ],
        "resourceType": "Encounter"
      }
    },
    {
      "fullUrl": "Encounter/ec000000-0000-0000-0000-0000000000d4",
      "resource": {
        "id": "ec000000-0000-0000-0000-0000000000d4",
        "class": {
          "code": "AMB",
          "system": "http://terminology.hl7.org/CodeSystem/v3-ActCode",
          "display": "AMB"
        },
        "status": "in-progress",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "resourceType": "Encounter"
      }
    },
    {
      "fullUrl": "ServiceRequest/5a000000-0000-0000-0000-0000000000a1",
      "resource": {
        "id": "5a000000-0000-0000-0000-0000000000a1",
        "code": {
          "text": "CBC panel - Blood by Automated count",
          "coding": [
            {
              "code": "58410-2",
              "system": "http://loinc.org",
              "display": "CBC panel - Blood by Automated count"
            }
          ]
        },
        "note": [
          {
            "text": "Unclaimed CBC for the dev lab inbox (routine)."
          }
        ],
        "intent": "order",
        "status": "active",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d3"
        },
        "resourceType": "ServiceRequest"
      }
    },
    {
      "fullUrl": "ServiceRequest/5a000000-0000-0000-0000-0000000000a2",
      "resource": {
        "id": "5a000000-0000-0000-0000-0000000000a2",
        "code": {
          "text": "Comprehensive metabolic 2000 panel - Serum or Plasma",
          "coding": [
            {
              "code": "24323-8",
              "system": "http://loinc.org",
              "display": "Comprehensive metabolic 2000 panel - Serum or Plasma"
            }
          ]
        },
        "note": [
          {
            "text": "Unclaimed CMP for the dev lab inbox (urgent)."
          }
        ],
        "intent": "order",
        "status": "active",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d3"
        },
        "resourceType": "ServiceRequest"
      }
    },
    {
      "fullUrl": "ServiceRequest/5a000000-0000-0000-0000-0000000000a3",
      "resource": {
        "id": "5a000000-0000-0000-0000-0000000000a3",
        "code": {
          "text": "Lipid 1996 panel - Serum or Plasma",
          "coding": [
            {
              "code": "24331-1",
              "system": "http://loinc.org",
              "display": "Lipid 1996 panel - Serum or Plasma"
            }
          ]
        },
        "note": [
          {
            "text": "Lab order to be pre-accepted by the Dev Diagnostic Lab (In-progress once 05-02 lands)."
          }
        ],
        "intent": "order",
        "status": "active",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d3"
        },
        "resourceType": "ServiceRequest"
      }
    },
    {
      "fullUrl": "ServiceRequest/5e000000-0000-0000-0000-0000000000d1",
      "resource": {
        "id": "5e000000-0000-0000-0000-0000000000d1",
        "code": {
          "text": "CBC panel - Blood by Automated count",
          "coding": [
            {
              "code": "58410-2",
              "system": "http://loinc.org",
              "display": "CBC panel - Blood by Automated count"
            }
          ]
        },
        "note": [
          {
            "text": "Rule out bacterial infection given persistent fever."
          }
        ],
        "intent": "order",
        "status": "active",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d3"
        },
        "resourceType": "ServiceRequest"
      }
    },
    {
      "fullUrl": "ServiceRequest/ef000000-0000-0000-0000-0000000000e3",
      "resource": {
        "id": "ef000000-0000-0000-0000-0000000000e3",
        "code": {
          "text": "Lipid panel",
          "coding": [
            {
              "display": "Lipid panel"
            }
          ]
        },
        "intent": "order",
        "status": "completed",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d2"
        },
        "resourceType": "ServiceRequest"
      }
    },
    {
      "fullUrl": "DiagnosticReport/d5000000-0000-0000-0000-0000000000d1",
      "resource": {
        "id": "d5000000-0000-0000-0000-0000000000d1",
        "code": {
          "text": "Hemoglobin A1c/Hemoglobin.total in Blood",
          "coding": [
            {
              "code": "4548-4",
              "system": "http://loinc.org",
              "display": "Hemoglobin A1c/Hemoglobin.total in Blood"
            }
          ]
        },
        "result": [],
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "conclusion": "HbA1c 6.8% — improved glycaemic control. Continue metformin; recheck in 3 months.",
        "resourceType": "DiagnosticReport"
      }
    },
    {
      "fullUrl": "DiagnosticReport/df000000-0000-0000-0000-0000000000e4",
      "resource": {
        "id": "df000000-0000-0000-0000-0000000000e4",
        "code": {
          "text": "Lipid panel — resulted",
          "coding": [
            {
              "display": "Lipid panel — resulted"
            }
          ]
        },
        "result": [],
        "status": "final",
        "basedOn": [
          {
            "reference": "ServiceRequest/ef000000-0000-0000-0000-0000000000e3"
          }
        ],
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "conclusion": "Total cholesterol borderline; LDL within target. Recheck in 6 months.",
        "resourceType": "DiagnosticReport"
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000001",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000001",
        "code": {
          "text": "Systolic blood pressure",
          "coding": [
            {
              "code": "8480-6",
              "system": "http://loinc.org",
              "display": "Systolic blood pressure"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d1"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "mmHg",
          "unit": "mmHg",
          "value": 138,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000002",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000002",
        "code": {
          "text": "Systolic blood pressure",
          "coding": [
            {
              "code": "8480-6",
              "system": "http://loinc.org",
              "display": "Systolic blood pressure"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d2"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "mmHg",
          "unit": "mmHg",
          "value": 128,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000003",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000003",
        "code": {
          "text": "Heart rate",
          "coding": [
            {
              "code": "8867-4",
              "system": "http://loinc.org",
              "display": "Heart rate"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d1"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "beats/min",
          "unit": "beats/min",
          "value": 82,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000004",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000004",
        "code": {
          "text": "Heart rate",
          "coding": [
            {
              "code": "8867-4",
              "system": "http://loinc.org",
              "display": "Heart rate"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d2"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "beats/min",
          "unit": "beats/min",
          "value": 76,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000005",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000005",
        "code": {
          "text": "Body weight",
          "coding": [
            {
              "code": "29463-7",
              "system": "http://loinc.org",
              "display": "Body weight"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d1"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "kg",
          "unit": "kg",
          "value": 84,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000006",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000006",
        "code": {
          "text": "Body weight",
          "coding": [
            {
              "code": "29463-7",
              "system": "http://loinc.org",
              "display": "Body weight"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d2"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "kg",
          "unit": "kg",
          "value": 81,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000007",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000007",
        "code": {
          "text": "Fasting glucose",
          "coding": [
            {
              "code": "1558-6",
              "system": "http://loinc.org",
              "display": "Fasting glucose"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d1"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "mg/dL",
          "unit": "mg/dL",
          "value": 132,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000008",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000008",
        "code": {
          "text": "Fasting glucose",
          "coding": [
            {
              "code": "1558-6",
              "system": "http://loinc.org",
              "display": "Fasting glucose"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d2"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "mg/dL",
          "unit": "mg/dL",
          "value": 108,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-000000000009",
      "resource": {
        "id": "0b000000-0000-0000-0000-000000000009",
        "code": {
          "text": "Body mass index (BMI)",
          "coding": [
            {
              "code": "39156-5",
              "system": "http://loinc.org",
              "display": "Body mass index (BMI)"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d1"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "kg/m2",
          "unit": "kg/m2",
          "value": 27.4,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-00000000000a",
      "resource": {
        "id": "0b000000-0000-0000-0000-00000000000a",
        "code": {
          "text": "Body mass index (BMI)",
          "coding": [
            {
              "code": "39156-5",
              "system": "http://loinc.org",
              "display": "Body mass index (BMI)"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d2"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "kg/m2",
          "unit": "kg/m2",
          "value": 26.4,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-00000000000b",
      "resource": {
        "id": "0b000000-0000-0000-0000-00000000000b",
        "code": {
          "text": "Systolic blood pressure",
          "coding": [
            {
              "code": "8480-6",
              "system": "http://loinc.org",
              "display": "Systolic blood pressure"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d3"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "mmHg",
          "unit": "mmHg",
          "value": 124,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "Observation/0b000000-0000-0000-0000-00000000000c",
      "resource": {
        "id": "0b000000-0000-0000-0000-00000000000c",
        "code": {
          "text": "Body temperature",
          "coding": [
            {
              "code": "8310-5",
              "system": "http://loinc.org",
              "display": "Body temperature"
            }
          ]
        },
        "status": "final",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d3"
        },
        "resourceType": "Observation",
        "valueQuantity": {
          "code": "°C",
          "unit": "°C",
          "value": 37.8,
          "system": "http://unitsofmeasure.org"
        }
      }
    },
    {
      "fullUrl": "MedicationRequest/3d000000-0000-0000-0000-0000000000d3",
      "resource": {
        "id": "3d000000-0000-0000-0000-0000000000d3",
        "intent": "order",
        "status": "active",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d3"
        },
        "resourceType": "MedicationRequest",
        "dosageInstruction": [
          {
            "text": "Take one tablet every 6 hours as needed, max 4 per day."
          }
        ],
        "medicationCodeableConcept": {
          "text": "Paracetamol 500mg tablet",
          "coding": [
            {
              "code": "PARA-500",
              "system": "urn:wumi:formulary",
              "display": "Paracetamol 500mg tablet"
            }
          ]
        }
      }
    },
    {
      "fullUrl": "MedicationRequest/ed000000-0000-0000-0000-0000000000d1",
      "resource": {
        "id": "ed000000-0000-0000-0000-0000000000d1",
        "intent": "order",
        "status": "active",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d2"
        },
        "resourceType": "MedicationRequest",
        "dosageInstruction": [
          {
            "text": "Take one tablet twice daily with meals."
          }
        ],
        "medicationCodeableConcept": {
          "text": "Metformin 500mg tablet",
          "coding": [
            {
              "code": "METF-500",
              "system": "urn:wumi:formulary",
              "display": "Metformin 500mg tablet"
            }
          ]
        }
      }
    },
    {
      "fullUrl": "MedicationRequest/ed000000-0000-0000-0000-0000000000e2",
      "resource": {
        "id": "ed000000-0000-0000-0000-0000000000e2",
        "intent": "order",
        "status": "active",
        "subject": {
          "reference": "Patient/e0000000-0000-0000-0000-0000000000d1"
        },
        "encounter": {
          "reference": "Encounter/ec000000-0000-0000-0000-0000000000d4"
        },
        "resourceType": "MedicationRequest",
        "dosageInstruction": [
          {
            "text": "Refill — continue as before."
          }
        ],
        "priorPrescription": {
          "reference": "MedicationRequest/ed000000-0000-0000-0000-0000000000d1"
        },
        "medicationCodeableConcept": {
          "text": "Metformin 500mg tablet",
          "coding": [
            {
              "code": "METF-500",
              "system": "urn:wumi:formulary",
              "display": "Metformin 500mg tablet"
            }
          ]
        }
      }
    }
  ],
  "resourceType": "Bundle"
}

$golden$::jsonb;
$$;

-- An outsider with a facility but no treatment relationship to the seeded patient.
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','fa000000-0000-0000-0000-000000000001','authenticated','authenticated','fh_outside@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('fb000000-0000-0000-0000-000000000001','FHIR Test — Elsewhere','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('fa000000-0000-0000-0000-000000000001','fb000000-0000-0000-0000-000000000001','doctor');

-- A Consent row with a STABLE id so the Consent resource can be compared by field too.
INSERT INTO public.consents
  (id, patient_id, grantee_type, grantee_facility_id, scope, category, status, purpose)
VALUES
  ('fc000000-0000-0000-0000-000000000001','e0000000-0000-0000-0000-0000000000d1',
   'facility','00000000-0000-0000-0000-0000000000c1','whole','encounters','active','records.share');

-- The Dev Doctor holds an in-progress encounter for the seeded patient at the Dev Clinic.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','d0000000-0000-0000-0000-000000000002')::text, true);

-- (1) ALLOW — the treating clinician exports, and the envelope is a FHIR Bundle.
SELECT is(
  public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') ->> 'resourceType',
  'Bundle',
  '(1) ALLOW: treating clinician gets a FHIR Bundle');

SELECT is(
  public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') ->> 'type',
  'collection',
  '(2) the bundle declares type=collection');

-- (3) Required resource keys on every entry; envelope keys present.
SELECT ok(
  (SELECT bool_and(e ? 'fullUrl' AND e ? 'resource'
                   AND e -> 'resource' ? 'resourceType'
                   AND e -> 'resource' ? 'id')
    FROM jsonb_array_elements(
      public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') -> 'entry') e)
  AND public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') ?& array['resourceType','type','entry','meta','exported_by'],
  '(3) every entry is fullUrl+resource(resourceType,id); envelope has the required keys');

-- (4) All eight required resource types are emitted (Consent seeded above).
SELECT is(
  (SELECT array_agg(DISTINCT e -> 'resource' ->> 'resourceType' ORDER BY e -> 'resource' ->> 'resourceType')
     FROM jsonb_array_elements(
       public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') -> 'entry') e),
  ARRAY['Consent','DiagnosticReport','Encounter','MedicationRequest','Observation','Patient','Provenance','ServiceRequest']::text[],
  '(4) Patient/Encounter/Observation/DiagnosticReport/ServiceRequest/MedicationRequest/Provenance/Consent all present');

-- (5) Field-by-field golden comparison: every deterministic field of every golden resource matches.
--     Only resources in the fixture set are compared (runtime rows and random-id Provenance ignored).
SELECT is(
  (SELECT COALESCE(array_agg(d ORDER BY d), ARRAY[]::text[])
     FROM (
       SELECT fhir_test_diff(
                (SELECT e -> 'resource' FROM jsonb_array_elements(
                   public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') -> 'entry') e
                  WHERE e -> 'resource' ->> 'id' = g -> 'resource' ->> 'id'
                    AND e -> 'resource' ->> 'resourceType' = g -> 'resource' ->> 'resourceType'
                  LIMIT 1),
                g -> 'resource',
                g -> 'resource' ->> 'resourceType' || '/' || (g -> 'resource' ->> 'id')) AS d
         FROM jsonb_array_elements(fhir_test_golden() -> 'entry') g
     ) diffs
     WHERE d IS NOT NULL AND d <> ''),
  ARRAY[]::text[],
  '(5) golden bundle: every deterministic field of 27 seeded resources matches field by field');

-- (6) Every golden resource id was actually found in the export (a pass on an empty comparison is not a pass).
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(fhir_test_golden() -> 'entry') g
    WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(
                    public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') -> 'entry') e
                   WHERE e -> 'resource' ->> 'id' = g -> 'resource' ->> 'id')),
  27,
  '(6) all 27 golden resources are present in the export');

-- (7) Volatile fields are present (checked for presence, not value).
SELECT ok(
  public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') -> 'meta' ? 'lastUpdated'
  AND (SELECT bool_and(e -> 'resource' ? 'identifier')
         FROM jsonb_array_elements(public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') -> 'entry') e
        WHERE e -> 'resource' ->> 'resourceType' = 'Patient')
  AND (SELECT count(*) > 0 FROM jsonb_array_elements(
         public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') -> 'entry') e
        WHERE e -> 'resource' ->> 'resourceType' = 'Encounter'
          AND e -> 'resource' -> 'period' ? 'start'),
  '(7) timestamps/app-id exist (presence), though their values are not golden-compared');

-- (8) Merged patient exports whole: a duplicate's observation is in the family bundle.
INSERT INTO public.patients (id, app_id, given_name, family_name, merged_into, merged_at, merged_by)
VALUES ('fd000000-0000-0000-0000-000000000001','FHIR-DUP','Dev','Patient',
        'e0000000-0000-0000-0000-0000000000d1', now(),
        'd0000000-0000-0000-0000-000000000002');
INSERT INTO public.observations (id, patient_id, status, code_system, code_code, value_type, value_quantity, value_unit)
VALUES ('fd000000-0000-0000-0000-000000000002','fd000000-0000-0000-0000-000000000001',
        'final','http://loinc.org','8480-6','quantity',99,'mmHg');
SELECT ok(
  (SELECT count(*) = 1 FROM jsonb_array_elements(
     public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1') -> 'entry') e
    WHERE e -> 'resource' ->> 'id' = 'fd000000-0000-0000-0000-000000000002'),
  '(8) a merged-away duplicate''s observation is in the survivor''s FHIR bundle');

-- (9) No ciphertext reaches the file.
SELECT ok(
  public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1')::text NOT LIKE '%_cipher%',
  '(9) no *_cipher key reaches the bundle');

-- (10) A download is a disclosure - recorded with the patient.
SELECT public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1');
SELECT ok(
  EXISTS (SELECT 1 FROM authz.audit_log
           WHERE table_name = 'fhir_bundle' AND action = 'EXPORT'
             AND row_pk = 'e0000000-0000-0000-0000-0000000000d1'
             AND actor_uid = 'd0000000-0000-0000-0000-000000000002'),
  '(10) the export writes one EXPORT audit row naming patient and caller');

-- (11) DENY - a clinician with no treatment relationship cannot export.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','fa000000-0000-0000-0000-000000000001')::text, true);
SELECT throws_ok(
  $$SELECT public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1')$$,
  'P0001', 'not_authorized',
  '(11) DENY: no treatment relationship, no bundle - the chart''s own gate');

-- (12) DENY - no session.
SELECT set_config('request.jwt.claims', NULL::text, true);
SELECT throws_ok(
  $$SELECT public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1')$$,
  'P0001', 'not_authenticated',
  '(12) DENY: an anonymous call is refused with not_authenticated');

SELECT * FROM finish();
ROLLBACK;
