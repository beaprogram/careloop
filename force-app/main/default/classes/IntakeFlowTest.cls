/**
 * Runs the autolaunched CareLoop_Intake_Reserve flow from Apex. The screen flow CareLoop_Intake
 * only collects input and calls this subflow.
 */
@IsTest
private class IntakeFlowTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Harbourline',
      'Basic Folding Walker',
      'Walker'
    );
    TestDataFactory.createItems(m.Id, 2, 'Available');
    insert as system new Contact(
      FirstName = 'Existing',
      LastName = 'Borrower',
      Email = 'existing.borrower@example.com'
    );
  }

  private static Flow.Interview run(Map<String, Object> inputs) {
    Flow.Interview interview = Flow.Interview.createInterview(
      'CareLoop_Intake_Reserve',
      inputs
    );
    interview.start();
    return interview;
  }

  private static Map<String, Object> inputs(Id itemId, String email) {
    return new Map<String, Object>{
      'firstName' => 'Synthetic',
      'lastName' => 'Person',
      'email' => email,
      'phone' => '902-555-0199',
      'itemId' => itemId,
      'dueDate' => Date.today().addDays(21)
    };
  }

  @IsTest
  static void createsNewBorrowerAndReserves() {
    Id itemId = [SELECT Id FROM Equipment_Item__c WITH SYSTEM_MODE LIMIT 1].Id;
    Flow.Interview interview;
    System.runAs(TestDataFactory.staffUser()) {
      interview = run(inputs(itemId, 'new.person@example.com'));
    }
    Assert.areEqual(
      true,
      interview.getVariableValue('success'),
      (String) interview.getVariableValue('message')
    );
    Id loanId = (Id) (String) interview.getVariableValue('loanId');
    Loan__c loan = [
      SELECT Borrower__r.Email, Channel__c, Due_Date__c
      FROM Loan__c
      WHERE Id = :loanId
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('new.person@example.com', loan.Borrower__r.Email);
    Assert.areEqual('Intake Flow', loan.Channel__c);
    Assert.areEqual(Date.today().addDays(21), loan.Due_Date__c);
  }

  @IsTest
  static void reusesExistingBorrowerByEmail() {
    Id itemId = [SELECT Id FROM Equipment_Item__c WITH SYSTEM_MODE LIMIT 1].Id;
    Id existing = [
      SELECT Id
      FROM Contact
      WHERE Email = 'existing.borrower@example.com'
      WITH SYSTEM_MODE
    ]
    .Id;
    Flow.Interview interview;
    System.runAs(TestDataFactory.staffUser()) {
      interview = run(inputs(itemId, 'existing.borrower@example.com'));
    }
    Assert.areEqual(true, interview.getVariableValue('success'));
    Assert.areEqual(
      String.valueOf(existing),
      (String) interview.getVariableValue('borrowerId')
    );
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Contact WITH SYSTEM_MODE],
      'No duplicate borrower created'
    );
  }

  @IsTest
  static void unavailableItemReturnsMessageNotFault() {
    User staffUser = TestDataFactory.staffUser();
    Equipment_Item__c item = [
      SELECT Id
      FROM Equipment_Item__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    item.Status__c = 'Inspection';
    update as system item;
    Flow.Interview interview;
    System.runAs(staffUser) {
      interview = run(inputs(item.Id, 'existing.borrower@example.com'));
    }
    Assert.areEqual(false, interview.getVariableValue('success'));
    Assert.areEqual(
      ReservationService.ITEM_NOT_AVAILABLE,
      interview.getVariableValue('errorCode')
    );
  }

  @IsTest
  static void faultPathCatchesRecordErrors() {
    Id itemId = [SELECT Id FROM Equipment_Item__c WITH SYSTEM_MODE LIMIT 1].Id;
    Map<String, Object> bad = inputs(itemId, 'missing.lastname@example.com');
    bad.put('lastName', null);
    Flow.Interview interview;
    System.runAs(TestDataFactory.staffUser()) {
      interview = run(bad);
    }
    Assert.areEqual(false, interview.getVariableValue('success'));
    Assert.areEqual(
      'FLOW_FAULT',
      interview.getVariableValue('errorCode'),
      'Missing last name goes down the fault path'
    );
    Assert.isNotNull(interview.getVariableValue('message'));
  }
}
