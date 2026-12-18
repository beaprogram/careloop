@IsTest
private class InspectionServiceTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    List<Equipment_Item__c> items = TestDataFactory.createItems(
      m.Id,
      2,
      'Available'
    );
    items[0].Asset_Tag__c = 'INS-TEST-1';
    items[1].Asset_Tag__c = 'INS-TEST-2';
    update as system items;
  }

  private static InspectionService.Message msg(
    String id,
    String tag,
    Datetime at,
    String result
  ) {
    InspectionService.Message m = new InspectionService.Message();
    m.messageId = id;
    m.assetTag = tag;
    m.inspectedAt = at;
    m.result = result;
    m.notes = 'Synthetic note';
    m.inspectorRef = 'INSP-07';
    return m;
  }

  private static InspectionService.Outcome send(InspectionService.Message m) {
    return InspectionService.receive(
      new List<InspectionService.Message>{ m }
    )[0];
  }

  private static Equipment_Item__c item(String tag) {
    return [
      SELECT
        Last_Inspection_At__c,
        Last_Inspected_On__c,
        Last_Inspection_Result__c,
        Status__c
      FROM Equipment_Item__c
      WHERE Asset_Tag__c = :tag
      WITH SYSTEM_MODE
    ];
  }

  @IsTest
  static void newInspectionIsStoredAndApplied() {
    Datetime at = Datetime.now().addHours(-2);
    InspectionService.Outcome o;
    // The service stores the inspection date in the calling user's time zone, so the
    // expected date is read in that same user context (docs/runbook.md RB-013).
    Date expectedDay;
    System.runAs(TestDataFactory.integrationUser()) {
      expectedDay = at.date();
      o = send(msg('m-1', 'INS-TEST-1', at, 'Pass'));
    }
    Assert.isTrue(o.success, o.message);
    Assert.areEqual(InspectionService.APPLIED, o.status);
    Equipment_Item__c i = item('INS-TEST-1');
    Assert.areEqual(at, i.Last_Inspection_At__c);
    Assert.areEqual(expectedDay, i.Last_Inspected_On__c);
    Assert.areEqual('Pass', i.Last_Inspection_Result__c);
    Assert.areEqual(
      'Available',
      i.Status__c,
      'The API never changes item status'
    );
    Inspection__c ins = [
      SELECT Applied__c, Received_On__c, Inspector_Ref__c
      FROM Inspection__c
      WHERE Id = :o.inspectionId
      WITH SYSTEM_MODE
    ];
    Assert.isTrue(ins.Applied__c);
    Assert.isNotNull(ins.Received_On__c);
  }

  @IsTest
  static void repeatedMessageChangesNothing() {
    Datetime at = Datetime.now().addHours(-2);
    InspectionService.Outcome first;
    InspectionService.Outcome again;
    System.runAs(TestDataFactory.integrationUser()) {
      first = send(msg('m-dup', 'INS-TEST-1', at, 'Pass'));
      // Same ID, different content: still a repeat, ignored.
      again = send(msg('m-dup', 'INS-TEST-1', at.addHours(1), 'Fail'));
    }
    Assert.areEqual(InspectionService.DUPLICATE, again.status);
    Assert.isTrue(again.success);
    Assert.areEqual(first.inspectionId, again.inspectionId);
    Assert.areEqual(1, [SELECT COUNT() FROM Inspection__c WITH SYSTEM_MODE]);
    Assert.areEqual('Pass', item('INS-TEST-1').Last_Inspection_Result__c);
  }

  @IsTest
  static void olderMessageArrivingLateIsStoredButNotApplied() {
    Datetime newer = Datetime.now().addHours(-1);
    Datetime older = Datetime.now().addHours(-5);
    InspectionService.Outcome late;
    System.runAs(TestDataFactory.integrationUser()) {
      send(msg('m-new', 'INS-TEST-1', newer, 'Needs Repair'));
      late = send(msg('m-old', 'INS-TEST-1', older, 'Pass'));
    }
    Assert.isTrue(late.success);
    Assert.areEqual(InspectionService.STORED_NOT_APPLIED, late.status);
    Equipment_Item__c i = item('INS-TEST-1');
    Assert.areEqual(newer, i.Last_Inspection_At__c);
    Assert.areEqual('Needs Repair', i.Last_Inspection_Result__c);
    Assert.isFalse(
      [
        SELECT Applied__c
        FROM Inspection__c
        WHERE Message_Id__c = 'm-old'
        WITH SYSTEM_MODE
      ]
      .Applied__c
    );
    Assert.areEqual(
      2,
      [SELECT COUNT() FROM Inspection__c WITH SYSTEM_MODE],
      'History keeps both'
    );
  }

  @IsTest
  static void batchAppliesOnlyTheNewestPerItem() {
    Datetime t = Datetime.now().addDays(-1);
    List<InspectionService.Outcome> out;
    System.runAs(TestDataFactory.integrationUser()) {
      out = InspectionService.receive(
        new List<InspectionService.Message>{
          msg('b-1', 'INS-TEST-1', t.addHours(3), 'Fail'),
          msg('b-2', 'INS-TEST-1', t.addHours(1), 'Pass'),
          msg('b-3', 'INS-TEST-2', t, 'Pass'),
          msg('b-1', 'INS-TEST-1', t.addHours(3), 'Fail'),
          msg('b-4', 'NO-SUCH-TAG', t, 'Pass')
        }
      );
    }
    Assert.areEqual(InspectionService.APPLIED, out[0].status);
    Assert.areEqual(InspectionService.STORED_NOT_APPLIED, out[1].status);
    Assert.areEqual(InspectionService.APPLIED, out[2].status);
    Assert.areEqual(
      InspectionService.DUPLICATE,
      out[3].status,
      'Repeat inside one batch'
    );
    Assert.areEqual(InspectionService.ITEM_NOT_FOUND, out[4].errorCode);
    Assert.areEqual('Fail', item('INS-TEST-1').Last_Inspection_Result__c);
    Assert.areEqual(3, [SELECT COUNT() FROM Inspection__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void invalidInputIsRejected() {
    Datetime now = Datetime.now();
    List<InspectionService.Outcome> out = InspectionService.receive(
      new List<InspectionService.Message>{
        msg(null, 'INS-TEST-1', now, 'Pass'),
        msg('x', 'INS-TEST-1', now, 'Excellent'),
        msg('y', 'INS-TEST-1', now.addDays(1), 'Pass'),
        msg('z'.repeat(81), 'INS-TEST-1', now, 'Pass'),
        null
      }
    );
    Assert.areEqual(InspectionService.MISSING_INPUT, out[0].errorCode);
    Assert.areEqual(InspectionService.BAD_RESULT, out[1].errorCode);
    Assert.areEqual(InspectionService.MISSING_INPUT, out[2].errorCode);
    Assert.isTrue(out[2].message.contains('future'));
    Assert.areEqual(InspectionService.MISSING_INPUT, out[3].errorCode);
    Assert.areEqual(InspectionService.MISSING_INPUT, out[4].errorCode);
    Assert.areEqual(0, [SELECT COUNT() FROM Inspection__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void userWithoutThePermissionSetIsRefused() {
    InspectionService.Outcome o;
    System.runAs(TestDataFactory.createUser('noperm', new List<String>())) {
      o = send(msg('m-np', 'INS-TEST-1', Datetime.now().addHours(-1), 'Pass'));
    }
    Assert.isFalse(o.success);
    Assert.areEqual(InspectionService.NO_ACCESS, o.errorCode);
    Assert.areEqual(0, [SELECT COUNT() FROM Inspection__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void staffCannotSendInspections() {
    InspectionService.Outcome o;
    System.runAs(TestDataFactory.staffUser()) {
      o = send(
        msg('m-staff', 'INS-TEST-1', Datetime.now().addHours(-1), 'Pass')
      );
    }
    Assert.isFalse(o.success);
    Assert.areEqual(InspectionService.NO_ACCESS, o.errorCode, o.message);
  }
}
