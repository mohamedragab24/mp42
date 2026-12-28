import 'package:fahmani/data/categories_tree.dart';
import 'package:fahmani/services/taxonomy_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// W-56: الموبايل بقى بيحفظ معرّفات الشجرة الموحدة مش الأسماء العربية.
void main() {
  group('CategoryChoice payload', () {
    test('بيحفظ المعرّفات من الشجرة الموحدة', () {
      const c = CategoryChoice(
        main: 'academic',
        mainLabel: 'التعليم الأكاديمي',
        sub: 'academic-university',
        subLabel: 'تعليم جامعي',
      );
      expect(c.toFields(), {
        'category': 'academic',
        'categorySub': 'academic-university',
      });
    });

    test('«غير ذلك» بتبعت النص الحر في categoryCustom', () {
      const c = CategoryChoice(main: 'other', mainLabel: 'أخرى', custom: 'كورسات طب بيطري');
      expect(c.toFields(), {
        'category': 'other',
        'categorySub': '',
        'categoryCustom': 'كورسات طب بيطري',
      });
    });

    test('categoryOpt مابتبعتش فاضية', () {
      const c = CategoryChoice(main: 'skills', sub: 'skills-design');
      expect(c.toFields().containsKey('categoryOpt'), isFalse);
    });

    test('العرض بيستخدم الأسماء العربية', () {
      const c = CategoryChoice(
        main: 'academic',
        mainLabel: 'التعليم الأكاديمي',
        sub: 'academic-university',
        subLabel: 'تعليم جامعي',
      );
      expect(prettyCategory(c), 'التعليم الأكاديمي › تعليم جامعي');
      expect(prettyCategoryLeaf(c), 'تعليم جامعي');
    });

    test('بيانات قديمة بأسماء عربية تفضل زي ما هي', () {
      final c = CategoryChoice.fromMap(const {
        'category': 'التعليم الأكاديمي',
        'categorySub': 'التعليم الجامعي',
      });
      expect(c.toFields()['category'], 'التعليم الأكاديمي');
      expect(prettyCategory(c), 'التعليم الأكاديمي › التعليم الجامعي');
    });
  });

  group('شجرة التصنيفات من السيرفر', () {
    final t = Taxonomy.fromJson(const {
      'version': '2026-12-25.2',
      'tree': [
        {
          'id': 'academic',
          'label': 'التعليم الأكاديمي',
          'children': [
            {'id': 'academic-university', 'label': 'تعليم جامعي'},
          ],
        },
        {'id': 'other', 'label': 'أخرى', 'children': []},
      ],
    });

    test('بتقرا الجذور والفروع', () {
      expect(t.roots.map((e) => e.id), ['academic', 'other']);
      expect(t.childrenOf('academic').single.id, 'academic-university');
      expect(t.rootOf('academic-university'), 'academic');
    });

    test('بتحوّل المعرّف لاسم عربي', () {
      TaxonomyLabels.remember(t);
      expect(TaxonomyLabels.of('academic-university'), 'تعليم جامعي');
      expect(TaxonomyLabels.of('unknown-id'), 'unknown-id');
    });
  });
}
