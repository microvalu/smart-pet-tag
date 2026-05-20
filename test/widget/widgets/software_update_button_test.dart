import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/widgets/pet_list_card.dart';

void main() {
  testWidgets('SoftwareUpdateButton renders label + icon and fires onTap', (
    tester,
  ) async {
    var tapCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SoftwareUpdateButton(onTap: () => tapCount++)),
      ),
    );

    expect(find.text('Software update'), findsOneWidget);
    expect(find.byIcon(Icons.system_update_alt_rounded), findsOneWidget);

    await tester.tap(find.byType(SoftwareUpdateButton));
    expect(tapCount, 1);
  });
}
