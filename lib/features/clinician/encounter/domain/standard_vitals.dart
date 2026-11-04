import 'encounter_draft.dart';

/// The LOINC codes of the standard vital set (D4-17). Stable identifiers used to
/// merge reference bands, compute BMI, and de-dupe the "add a vital" catalog.
/// Every code is seeded in `public.codes` (…0028/…0050) so the observation write
/// FK-validates.
abstract final class StandardVitalCodes {
  static const String systolic = '8480-6';
  static const String diastolic = '8462-4';
  static const String heartRate = '8867-4';
  static const String temperature = '8310-5';
  static const String respiratoryRate = '9279-1';
  static const String spo2 = '59408-5';
  static const String weight = '29463-7';
  static const String height = '8302-2';
  static const String bmi = '39156-5';
  static const String glucose = '1558-6';
}

/// The clinician-configurable standard vital set shown by default (D4-17). Each
/// entry carries its LOINC code + the unit that matches `public.reference_ranges`
/// (so the band merge + out-of-range chip line up) + a concise clinical display
/// (the observation's `code_display`; medical terminology, shown verbatim like the
/// ICD-10/LOINC displays elsewhere). Weight + height are trend-only (no band); BMI
/// is auto-computed from weight + height when both are present.
const List<VitalEntry> kStandardVitals = [
  VitalEntry(loincCode: StandardVitalCodes.systolic, label: 'Systolic BP', unit: 'mmHg'),
  VitalEntry(loincCode: StandardVitalCodes.diastolic, label: 'Diastolic BP', unit: 'mmHg'),
  VitalEntry(loincCode: StandardVitalCodes.heartRate, label: 'Heart rate', unit: 'beats/min'),
  VitalEntry(loincCode: StandardVitalCodes.temperature, label: 'Temperature', unit: '°C'),
  VitalEntry(loincCode: StandardVitalCodes.respiratoryRate, label: 'Respiratory rate', unit: 'breaths/min'),
  VitalEntry(loincCode: StandardVitalCodes.spo2, label: 'SpO₂', unit: '%'),
  VitalEntry(loincCode: StandardVitalCodes.weight, label: 'Weight', unit: 'kg'),
  VitalEntry(loincCode: StandardVitalCodes.height, label: 'Height', unit: 'cm'),
  VitalEntry(loincCode: StandardVitalCodes.bmi, label: 'BMI', unit: 'kg/m2'),
  VitalEntry(loincCode: StandardVitalCodes.glucose, label: 'Fasting glucose', unit: 'mg/dL'),
];
