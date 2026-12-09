import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dalana_app/services/firestore_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeFirebaseFirestore extends Fake implements FirebaseFirestore {}

void main() {
  group('FirestoreService', () {
    test('uses injected Firestore instance', () {
      final fakeFirestore = _FakeFirebaseFirestore();
      final service = FirestoreService(firestore: fakeFirestore);

      expect(service.firestore, same(fakeFirestore));
    });

    test('exposes the injected Firestore instance through getter', () {
      final fakeFirestore = _FakeFirebaseFirestore();
      final service = FirestoreService(firestore: fakeFirestore);

      final FirebaseFirestore exposed = service.firestore;

      expect(identical(exposed, fakeFirestore), isTrue);
    });

    test(
      'default construction requires Firebase initialization (injectable path is supported for tests)',
      () {
        // FirebaseFirestore.instance throws when Firebase is not initialized.
        // This verifies the default path is wired without contacting production Firestore.
        expect(() => FirestoreService(), throwsA(anything));
      },
    );
  });
}
