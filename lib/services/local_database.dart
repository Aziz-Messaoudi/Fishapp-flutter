import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/alert.dart';
import '../models/tank.dart';

class LocalDatabase {
  LocalDatabase._();

  static final LocalDatabase instance = LocalDatabase._();
  Database? _database;

  Future<Database> get database async {
    final existing = _database;
    if (existing != null) return existing;

    final dbPath = await getDatabasesPath();
    final opened = await openDatabase(
      join(dbPath, 'fishapp.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE tanks (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            mode TEXT NOT NULL,
            status TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE alerts (
            id TEXT PRIMARY KEY,
            level TEXT NOT NULL,
            message TEXT NOT NULL,
            sent_at TEXT NOT NULL,
            acknowledged_at TEXT,
            acknowledged_by TEXT,
            real_cause TEXT
          )
        ''');
      },
    );
    _database = opened;
    return opened;
  }

  Future<List<Tank>> getTanks() async {
    final db = await database;
    final rows = await db.query('tanks', orderBy: 'name COLLATE NOCASE');
    return rows
        .map(
          (row) => Tank(
            id: row['id']! as String,
            name: row['name']! as String,
            mode: row['mode']! as String,
            status: row['status']! as String,
          ),
        )
        .toList();
  }

  Future<void> insertTank(Tank tank) async {
    final db = await database;
    await db.insert('tanks', {
      'id': tank.id,
      'name': tank.name,
      'mode': tank.mode,
      'status': tank.status,
    });
  }

  Future<void> updateTank(Tank tank) async {
    final db = await database;
    final updated = await db.update(
      'tanks',
      {'name': tank.name, 'mode': tank.mode, 'status': tank.status},
      where: 'id = ?',
      whereArgs: [tank.id],
    );
    if (updated != 1) {
      throw StateError('Tank ${tank.id} was not found in the local database.');
    }
  }

  Future<void> deleteTank(String id) async {
    final db = await database;
    final deleted = await db.delete('tanks', where: 'id = ?', whereArgs: [id]);
    if (deleted != 1) {
      throw StateError('Tank $id was not found in the local database.');
    }
  }

  Future<List<AlertItem>> getAlerts() async {
    final db = await database;
    final rows = await db.query('alerts', orderBy: 'sent_at DESC');
    return rows
        .map(
          (row) =>
              AlertItem(
                  id: row['id']! as String,
                  level: row['level']! as String,
                  message: row['message']! as String,
                  sentAt: DateTime.parse(row['sent_at']! as String),
                )
                ..acknowledgedAt = row['acknowledged_at'] == null
                    ? null
                    : DateTime.parse(row['acknowledged_at']! as String)
                ..acknowledgedBy = row['acknowledged_by'] as String?
                ..realCause = row['real_cause'] as String?,
        )
        .toList();
  }

  Future<void> insertAlert(AlertItem alert) async {
    final db = await database;
    await db.insert('alerts', _alertValues(alert));
  }

  Future<void> updateAlert(AlertItem alert) async {
    final db = await database;
    final values = _alertValues(alert)..remove('id');
    final updated = await db.update(
      'alerts',
      values,
      where: 'id = ?',
      whereArgs: [alert.id],
    );
    if (updated != 1) {
      throw StateError(
        'Alert ${alert.id} was not found in the local database.',
      );
    }
  }

  Future<void> deleteAlert(String id) async {
    final db = await database;
    final deleted = await db.delete('alerts', where: 'id = ?', whereArgs: [id]);
    if (deleted != 1) {
      throw StateError('Alert $id was not found in the local database.');
    }
  }

  Map<String, Object?> _alertValues(AlertItem alert) => {
    'id': alert.id,
    'level': alert.level,
    'message': alert.message,
    'sent_at': alert.sentAt.toIso8601String(),
    'acknowledged_at': alert.acknowledgedAt?.toIso8601String(),
    'acknowledged_by': alert.acknowledgedBy,
    'real_cause': alert.realCause,
  };
}
