part of '../../app/workspace.dart';

extension _UnavailableWorkspace on _WorkspaceState {
  Widget emptyWorkspace() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: stack([
          const Center(child: OrbitMark()),
          gap,
          Text(
            projects.any((p) => p['archived'] == 0)
                ? 'Choose a database to write SQL and design tables.'
                : 'Create a database to write SQL and design tables.',
            style: strong,
            textAlign: TextAlign.center,
          ),
          gap,
          primary(
            projects.isEmpty ? 'Create Your First Database' : 'Create Database',
            projectForm,
            icon: OrbitGlyph.plus,
          ),
          if (projects.isNotEmpty)
            TextButton(
              onPressed: projects.every((p) => p['archived'] == 1)
                  ? databasePage
                  : databases,
              child: Text(
                projects.every((p) => p['archived'] == 1)
                    ? 'Restore An Archived Database'
                    : 'Choose A Database',
              ),
            ).responsive(),
        ]),
      ),
    ),
  );
}
