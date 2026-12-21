import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;

class ProductInfo {
  final String name;
  final String brand;
  final bool fromCatalog;

  const ProductInfo({
    required this.name,
    required this.brand,
    this.fromCatalog = false,
  });
}

class ProductService {
  static const Duration _timeout = Duration(seconds: 8);
  static const String _userAgent = 'SpizApp/1.0 (maturita@spiz.local)';

  final http.Client _client;
  final FirebaseFirestore _firestore;

  ProductService({http.Client? client, FirebaseFirestore? firestore})
    : _client = client ?? http.Client(),
      _firestore = firestore ?? FirebaseFirestore.instance;

  String normalizeEan(String ean) => ean.replaceAll(RegExp(r'\s+'), '').trim();

  CollectionReference _catalogCollection(String householdId) {
    return _firestore
        .collection('households')
        .doc(householdId)
        .collection('products');
  }

  Future<ProductInfo?> lookup(String ean, {String? householdId}) async {
    final cleanEan = normalizeEan(ean);
    if (cleanEan.isEmpty) return null;

    if (householdId != null && householdId.isNotEmpty) {
      final fromCatalog = await _lookupInCatalog(householdId, cleanEan);
      if (fromCatalog != null) return fromCatalog;
    }

    return _lookupOpenFoodFacts(cleanEan);
  }

  Future<ProductInfo?> _lookupInCatalog(
    String householdId,
    String cleanEan,
  ) async {
    final docRef = _catalogCollection(householdId).doc(cleanEan);

    try {
      final cached = await docRef.get(const GetOptions(source: Source.cache));
      final info = _parseCatalogSnapshot(cached);
      if (info != null) return info;
    } catch (_) {}

    try {
      final snap = await docRef.get().timeout(_timeout);
      return _parseCatalogSnapshot(snap);
    } catch (_) {
      return null;
    }
  }

  ProductInfo? _parseCatalogSnapshot(DocumentSnapshot snap) {
    if (!snap.exists) return null;
    final raw = snap.data();
    if (raw is! Map) return null;

    final name = (raw['name'] as String? ?? '').trim();
    if (name.isEmpty) return null;

    final brand = (raw['brand'] as String? ?? '').trim();
    return ProductInfo(name: name, brand: brand, fromCatalog: true);
  }

  Future<ProductInfo?> _lookupOpenFoodFacts(String cleanEan) async {
    final uri = Uri.parse(
      'https://world.openfoodfacts.org/api/v2/product/$cleanEan.json'
      '?fields=product_name,brands',
    );

    try {
      final response = await _client
          .get(
            uri,
            headers: const {
              'User-Agent': _userAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(_timeout);

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;

      final status = decoded['status'];
      if (status != 1 && status != '1') return null;

      final product = decoded['product'];
      if (product is! Map<String, dynamic>) return null;

      final name = (product['product_name'] as String? ?? '').trim();
      if (name.isEmpty) return null;

      final rawBrands = (product['brands'] as String? ?? '').trim();
      final brand = rawBrands.isEmpty ? '' : rawBrands.split(',').first.trim();

      return ProductInfo(name: name, brand: brand, fromCatalog: false);
    } catch (_) {
      return null;
    }
  }

  void saveToHouseholdCatalog({
    required String householdId,
    required String ean,
    required String name,
    required String brand,
  }) {
    final cleanEan = normalizeEan(ean);
    final cleanName = name.trim();
    if (householdId.isEmpty || cleanEan.isEmpty || cleanName.isEmpty) return;

    _catalogCollection(householdId).doc(cleanEan).set({
      'name': cleanName,
      'brand': brand.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
