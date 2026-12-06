import 'package:flutter/material.dart';

import '../../dental/dental_parity_models_and_repository.dart';
import '../../dental/dental_stages_card.dart';
import '../../ed_mar/ed_mar_cards.dart';
import '../../ed_mar/ed_mar_models_and_repository.dart';
import '../../inpatient/inpatient_board_card.dart';
import '../../inpatient/inpatient_models_and_repository.dart';
import '../../rehabilitation/rehabilitation_models_and_repository.dart';
import '../../rehabilitation/rehabilitation_workspace_card.dart';
import '../../rooming/rooming_models_and_repository.dart';
import '../../rooming/rooming_vitals_card.dart';

/// 360x640-safe GoRouter hub screen for Rooming Vitals.
class RoomingHubScreen extends StatelessWidget {
  const RoomingHubScreen({super.key, this.contextData});

  final AppointmentRoomingContext? contextData;

  @override
  Widget build(BuildContext context) {
    final data = contextData ??
        const AppointmentRoomingContext(
          found: true,
          patientLabel: 'Arrived patient',
          canRecord: true,
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Rooming vitals')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          RoomingVitalsCard(contextData: data),
        ],
      ),
    );
  }
}

/// 360x640-safe GoRouter hub screen for Rehabilitation Workspace.
class RehabilitationHubScreen extends StatelessWidget {
  const RehabilitationHubScreen({super.key, this.workspace});

  final RehabilitationWorkspace? workspace;

  @override
  Widget build(BuildContext context) {
    final ws = workspace ??
        const RehabilitationWorkspace(
          editable: true,
          plans: <RehabilitationPlan>[],
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Rehabilitation workspace')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          RehabilitationWorkspaceCard(workspace: ws),
        ],
      ),
    );
  }
}

/// 360x640-safe GoRouter hub screen for Staged Dental Care.
class DentalStagesHubScreen extends StatelessWidget {
  const DentalStagesHubScreen({super.key, this.stages});

  final List<PatientDentalStage>? stages;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dental treatment stages')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          DentalStagesCard(stages: stages ?? const <PatientDentalStage>[]),
        ],
      ),
    );
  }
}

/// 360x640-safe GoRouter hub screen for Inpatient Bed Operations.
class InpatientBoardHubScreen extends StatelessWidget {
  const InpatientBoardHubScreen({super.key, this.board});

  final InpatientBoard? board;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Inpatient bed board')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          InpatientBoardCard(
            board: board ??
                const InpatientBoard(
                  beds: <InpatientBedItem>[],
                  configure: false,
                  operate: true,
                ),
          ),
        ],
      ),
    );
  }
}

/// 360x640-safe GoRouter hub screen for ED Triage, MAR & Shift Handover.
class EdMarHubScreen extends StatelessWidget {
  const EdMarHubScreen({
    super.key,
    this.triageBoard,
    this.marBoard,
  });

  final EdTriageBoard? triageBoard;
  final StayMarBoard? marBoard;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ED triage & MAR')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          EdTriageBoardCard(
            board: triageBoard ??
                const EdTriageBoard(
                  canTransfer: false,
                  cases: <EdTriageCaseItem>[],
                ),
          ),
          const SizedBox(height: 12),
          StayMarCard(
            board: marBoard ??
                const StayMarBoard(
                  canMar: false,
                  operate: true,
                  canTransfer: false,
                  slots: <MarSlotItem>[],
                ),
          ),
        ],
      ),
    );
  }
}
