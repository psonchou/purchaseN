import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:file_picker/file_picker.dart';
import 'package:excel/excel.dart' hide Border;

void main() {
  runApp(const PurchaseQueryApp());
}

class PurchaseQueryApp extends StatelessWidget {
  const PurchaseQueryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '進貨資料查詢',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueGrey),
        useMaterial3: true,
      ),
      home: const SearchHomePage(),
    );
  }
}

class SearchHomePage extends StatefulWidget {
  const SearchHomePage({super.key});

  @override
  State<SearchHomePage> createState() => _SearchHomePageState();
}

class _SearchHomePageState extends State<SearchHomePage> {
  Database? _database;
  List<dynamic> _searchResults = [];
  int _totalCount = 0;
  bool _isLoading = false;
  String _keyword = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initDatabase();
  }

  Future<void> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'purchase_records.db');

    _database = await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await _createTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('DROP TABLE IF EXISTS purchases');
          await _createTable(db);
        }
      },
    );
    _updateTotalCount();
  }

  Future<void> _createTable(Database db) async {
    await db.execute('''
      CREATE TABLE purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT,
        model TEXT,
        description TEXT,
        price TEXT,
        note TEXT
      )
    ''');
    await db.execute('CREATE INDEX idx_model ON purchases(model)');
    await db.execute('CREATE INDEX idx_desc ON purchases(description)');
  }

  Future<void> _updateTotalCount() async {
    if (_database == null) return;
    final count = Sqflite.firstIntValue(
      await _database!.rawQuery('SELECT COUNT(*) FROM purchases'),
    );
    setState(() {
      _totalCount = count ?? 0;
    });
  }

  Future<void> _importExcel() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );

      if (result == null || result.files.single.path == null) return;

      setState(() => _isLoading = true);

      var bytes = File(result.files.single.path!).readAsBytesSync();
      var excel = Excel.decodeBytes(bytes);

      var sheetName = excel.tables.keys.first;
      var sheet = excel.tables[sheetName];

      if (sheet != null && _database != null) {
        await _database!.transaction((txn) async {
          await txn.delete('purchases');

          for (int i = 1; i < sheet.maxRows; i++) {
            var row = sheet.row(i);
            if (row.isEmpty) continue;

            String date = row.isNotEmpty ? (row[0]?.value?.toString() ?? '') : '';
            String model = row.length > 1 ? (row[1]?.value?.toString() ?? '') : '';
            String desc = row.length > 2 ? (row[2]?.value?.toString() ?? '') : '';
            String price = row.length > 3 ? (row[3]?.value?.toString() ?? '') : '';
            String note = row.length > 4 ? (row[4]?.value?.toString() ?? '') : '';

            if (model.trim().isEmpty && desc.trim().isEmpty) continue;

            await txn.insert('purchases', {
              'date': date.trim(),
              'model': model.trim(),
              'description': desc.trim(),
              'price': price.trim(),
              'note': note.trim(),
            });
          }
        });
      }

      await _updateTotalCount();
      if (_keyword.trim().length >= 2) {
        await _performSearch(_keyword);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('匯入完成！目前共有 $_totalCount 筆進貨資料')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('匯入失敗，請確認檔案格式為 .xlsx：$e')),
        );
      }
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _performSearch(String query) async {
    setState(() {
      _keyword = query;
    });

    final trimmed = query.trim();
    if (trimmed.length < 2 || _database == null) {
      setState(() {
        _searchResults = [];
      });
      return;
    }

    final results = await _database!.query(
      'purchases',
      where: 'model LIKE ? OR description LIKE ? OR price LIKE ? OR note LIKE ? OR date LIKE ?',
      whereArgs: ['%$trimmed%', '%$trimmed%', '%$trimmed%', '%$trimmed%', '%$trimmed%'],
      orderBy: 'date DESC, id DESC',
      limit: 100,
    );

    setState(() {
      _searchResults = results;
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _database?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('進貨資料查詢', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('資料庫總計：$_totalCount 筆', style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
        backgroundColor: Colors.white,
        elevation: 1,
        actions: [
          TextButton.icon(
            onPressed: _isLoading ? null : _importExcel,
            icon: const Icon(Icons.upload_file),
            label: const Text('匯入 Excel'),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: TextField(
              controller: _searchController,
              onChanged: _performSearch,
              decoration: InputDecoration(
                hintText: '輸入至少 2 個字元搜尋型號、描述、價格或備註...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _keyword.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _performSearch('');
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.grey[100],
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (_isLoading) const LinearProgressIndicator(),
          Expanded(
            child: _buildResultList(),
          ),
        ],
      ),
    );
  }

  Widget _buildResultList() {
    if (_totalCount == 0) {
      return const Center(
        child: Text('尚無資料，請點擊右上角「匯入 Excel」', style: TextStyle(color: Colors.grey, fontSize: 16)),
      );
    }

    if (_keyword.trim().length < 2) {
      return const Center(
        child: Text('請輸入 2 個以上字元開始即時搜尋', style: TextStyle(color: Colors.grey, fontSize: 15)),
      );
    }

    if (_searchResults.isEmpty) {
      return const Center(
        child: Text('找不到符合的進貨資料', style: TextStyle(color: Colors.grey, fontSize: 16)),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _searchResults.length,
      itemBuilder: (context, index) {
        final item = _searchResults[index];
        final priceStr = item['price']?.toString().trim() ?? '';

        return Card(
          elevation: 0.5,
          color: Colors.white,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item['model'].toString().isEmpty ? '(無型號)' : item['model'],
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.blueGrey),
                      ),
                    ),
                    if (priceStr.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.green[50],
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.green.shade200),
                        ),
                        child: Text(
                          '\$$priceStr',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.green[800]),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.grey[200],
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        item['date'],
                        style: const TextStyle(fontSize: 12, color: Colors.black87),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item['description'],
                  style: const TextStyle(fontSize: 15, color: Colors.black87),
                ),
                if (item['note'].toString().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '備註：${item['note']}',
                    style: TextStyle(fontSize: 13, color: Colors.orange[800]),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
