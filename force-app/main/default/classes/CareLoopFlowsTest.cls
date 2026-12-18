/**
 * Tests the reminder subflow (called by the scheduled flow) and the inspection record-triggered
 * flow, including their fault paths.
 */
@IsTest
private class CareLoopFlowsTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    List<Equipment_Item__c> items = TestDataFactory.createItems(
      m.Id,
      4,
      'Available'
    );
    for (Integer i = 0; i < items.size(); i++) {
      items[i].Asset_Tag__c = 'FLOW-' + i;
    }
    update as system items;
  }

  private static Loan__c onLoan(Integer itemIndex, Date due) {
    Equipment_Item__c item = [
      SELECT Id
      FROM Equipment_Item__c
      WHERE Asset_Tag__c = :('FLOW-' + itemIndex)
      WITH SYSTEM_MODE
    ];
    Contact borrower = TestDataFactory.createBorrowers(1)[0];
    Loan__c loan = TestDataFactory.newLoan(item.Id, borrower.Id, 'On Loan');
    loan.Due_Date__c = due;
    loan.Checked_Out_On__c = Datetime.now().addDays(-40);
    insert as system loan;
    item.Status__c = 'On Loan';
    update as system item;
    return loan;
  }

  private static String remind(Object recordId) {
    Flow.Interview interview = Flow.Interview.createInterview(
      'CareLoop_Loan_Reminder',
      new Map<String, Object>{ 'recordId' => recordId }
    );
    interview.start();
    return (String) interview.getVariableValue('outcome');
  }

  @IsTest
  static void overdueLoanGetsOneReminderADay() {
    Loan__c loan = onLoan(0, Date.today().addDays(-2));
    Assert.areEqual('Overdue reminder', remind(loan.Id));
    Task t = [
      SELECT Subject, Priority, WhoId, WhatId, ActivityDate
      FROM Task
      WITH SYSTEM_MODE
    ];
    Assert.isTrue(t.Subject.startsWith('Overdue: '), t.Subject);
    Assert.areEqual('High', t.Priority);
    Assert.areEqual(loan.Id, t.WhatId);
    Assert.areEqual(loan.Borrower__c, t.WhoId);
    Assert.areEqual(
      Date.today(),
      [
        SELECT Last_Reminder_On__c
        FROM Loan__c
        WHERE Id = :loan.Id
        WITH SYSTEM_MODE
      ]
      .Last_Reminder_On__c
    );

    Assert.areEqual(
      'No reminder',
      remind(loan.Id),
      'Second run on the same day'
    );
    Assert.areEqual(1, [SELECT COUNT() FROM Task WITH SYSTEM_MODE]);
  }

  @IsTest
  static void dueSoonUsesThePolicyDays() {
    Integer days = LoanPolicySelector.getDefault()
      .Reminder_Days_Before_Due__c.intValue();
    Loan__c loan = onLoan(1, Date.today().addDays(days));
    Assert.areEqual('Due soon reminder', remind(loan.Id));
    Task t = [SELECT Subject, Priority FROM Task WITH SYSTEM_MODE];
    Assert.isTrue(
      t.Subject.startsWith('Due in ' + days + ' days: '),
      t.Subject
    );
    Assert.areEqual('Normal', t.Priority);
  }

  @IsTest
  static void loanNotDueYetGetsNothing() {
    Loan__c loan = onLoan(2, Date.today().addDays(20));
    Assert.areEqual('No reminder', remind(loan.Id));
    Assert.areEqual(
      'No reminder',
      remind('a0B000000000000AAA'),
      'Unknown loan'
    );
    Assert.areEqual(0, [SELECT COUNT() FROM Task WITH SYSTEM_MODE]);
  }

  @IsTest
  static void reminderFaultIsLogged() {
    // An ID of the wrong shape makes the lookup fail, which takes the fault path.
    Assert.areEqual('FAULT', remind('not-an-id'));
    Integration_Log__c log = [
      SELECT Operation__c, Status__c, Error_Category__c, Message__c
      FROM Integration_Log__c
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Flow: Loan reminder', log.Operation__c);
    Assert.areEqual('Needs Attention', log.Status__c);
    Assert.areEqual('Automation Fault', log.Error_Category__c);
    Assert.isTrue(String.isNotBlank(log.Message__c));
  }

  private static void inspect(String tag, String result, Integer hoursAgo) {
    InspectionService.Message m = new InspectionService.Message();
    m.messageId = 'flow-' + tag + '-' + result + '-' + hoursAgo;
    m.assetTag = tag;
    m.inspectedAt = Datetime.now().addHours(-hoursAgo);
    m.result = result;
    InspectionService.Outcome o = InspectionService.receive(
      new List<InspectionService.Message>{ m }
    )[0];
    Assert.isTrue(o.success, o.message);
  }

  private static String statusOf(String tag) {
    return [
      SELECT Status__c
      FROM Equipment_Item__c
      WHERE Asset_Tag__c = :tag
      WITH SYSTEM_MODE
    ]
    .Status__c;
  }

  @IsTest
  static void passReturnsAnItemFromInspectionToService() {
    Equipment_Item__c item = [
      SELECT Id
      FROM Equipment_Item__c
      WHERE Asset_Tag__c = 'FLOW-0'
      WITH SYSTEM_MODE
    ];
    item.Status__c = 'Inspection';
    update as system item;
    System.runAs(TestDataFactory.integrationUser()) {
      inspect('FLOW-0', 'Pass', 1);
    }
    Assert.areEqual('Available', statusOf('FLOW-0'));
    Assert.areEqual(0, [SELECT COUNT() FROM Task WITH SYSTEM_MODE]);
  }

  @IsTest
  static void failTakesAnAvailableItemOutOfCirculation() {
    System.runAs(TestDataFactory.integrationUser()) {
      inspect('FLOW-1', 'Fail', 1);
    }
    Assert.areEqual('Inspection', statusOf('FLOW-1'));
    Task t = [SELECT Subject, Priority, WhatId FROM Task WITH SYSTEM_MODE];
    Assert.areEqual(
      'Inspection Fail: FLOW-1. Arrange a repair or a new inspection.',
      t.Subject
    );
    Assert.areEqual('High', t.Priority);
  }

  @IsTest
  static void itemsOnLoanOrOnHoldKeepTheirStatus() {
    onLoan(2, Date.today().addDays(10));
    Equipment_Item__c held = [
      SELECT Id
      FROM Equipment_Item__c
      WHERE Asset_Tag__c = 'FLOW-3'
      WITH SYSTEM_MODE
    ];
    held.Status__c = 'Safety Hold';
    held.Hold_Reason__c = 'Recall 82734 (test)';
    update as system held;
    System.runAs(TestDataFactory.integrationUser()) {
      inspect('FLOW-2', 'Needs Repair', 1);
      inspect('FLOW-3', 'Pass', 1);
    }
    Assert.areEqual('On Loan', statusOf('FLOW-2'));
    Assert.areEqual(
      'Safety Hold',
      statusOf('FLOW-3'),
      'A pass never releases a safety hold'
    );
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Task WITH SYSTEM_MODE],
      'Only the failed item gets a task'
    );
  }

  @IsTest
  static void lateOlderInspectionDoesNotRunTheFlow() {
    System.runAs(TestDataFactory.integrationUser()) {
      inspect('FLOW-1', 'Pass', 1);
      inspect('FLOW-1', 'Fail', 10);
    }
    Assert.areEqual('Available', statusOf('FLOW-1'));
    Assert.areEqual(0, [SELECT COUNT() FROM Task WITH SYSTEM_MODE]);
  }
}
