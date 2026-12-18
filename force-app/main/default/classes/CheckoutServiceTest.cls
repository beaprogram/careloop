@IsTest
private class CheckoutServiceTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Tidewater Care',
      'TW-18 Transport Wheelchair',
      'Wheelchair'
    );
    List<Equipment_Item__c> items = TestDataFactory.createItems(
      m.Id,
      200,
      'Reserved'
    );
    Contact b = TestDataFactory.createBorrowers(1)[0];
    List<Loan__c> loans = new List<Loan__c>();
    for (Equipment_Item__c i : items) {
      loans.add(TestDataFactory.newLoan(i.Id, b.Id, 'Reserved'));
    }
    insert as system loans;
  }

  private static List<Id> loanIds(Integer n) {
    List<Id> ids = new List<Id>();
    for (Loan__c l : [
      SELECT Id
      FROM Loan__c
      WITH SYSTEM_MODE
      ORDER BY Name
      LIMIT :n
    ]) {
      ids.add(l.Id);
    }
    return ids;
  }

  private static Loan__c reload(Id loanId) {
    return [
      SELECT
        Status__c,
        Checked_Out_On__c,
        Returned_On__c,
        Checkout_Channel__c,
        Equipment_Item__r.Status__c
      FROM Loan__c
      WHERE Id = :loanId
      WITH SYSTEM_MODE
    ];
  }

  @IsTest
  static void checkOutThenReturn() {
    Id loanId = loanIds(1)[0];
    System.runAs(TestDataFactory.staffUser()) {
      CheckoutService.Result r = CheckoutService.checkOut(
        new List<Id>{ loanId },
        'Visualforce'
      )[0];
      Assert.isTrue(r.success, r.message);
      Loan__c l = reload(loanId);
      Assert.areEqual('On Loan', l.Status__c);
      Assert.areEqual('On Loan', l.Equipment_Item__r.Status__c);
      Assert.areEqual('Visualforce', l.Checkout_Channel__c);
      Assert.isNotNull(l.Checked_Out_On__c);

      r = CheckoutService.returnLoans(new List<Id>{ loanId })[0];
      Assert.isTrue(r.success, r.message);
      l = reload(loanId);
      Assert.areEqual('Returned', l.Status__c);
      Assert.areEqual(
        'Inspection',
        l.Equipment_Item__r.Status__c,
        'Returned items wait for inspection'
      );
      Assert.isNotNull(l.Returned_On__c);
    }
  }

  @IsTest
  static void cancelFreesTheItem() {
    Id loanId = loanIds(1)[0];
    System.runAs(TestDataFactory.staffUser()) {
      Assert.isTrue(CheckoutService.cancel(new List<Id>{ loanId })[0].success);
    }
    Loan__c l = reload(loanId);
    Assert.areEqual('Cancelled', l.Status__c);
    Assert.areEqual('Available', l.Equipment_Item__r.Status__c);
  }

  @IsTest
  static void wrongStatusIsRejected() {
    Id loanId = loanIds(1)[0];
    System.runAs(TestDataFactory.staffUser()) {
      CheckoutService.Result r = CheckoutService.returnLoans(
        new List<Id>{ loanId }
      )[0];
      Assert.isFalse(r.success);
      Assert.areEqual(CheckoutService.WRONG_STATUS, r.errorCode);
      CheckoutService.checkOut(new List<Id>{ loanId }, null);
      r = CheckoutService.checkOut(new List<Id>{ loanId }, null)[0];
      Assert.areEqual(
        CheckoutService.WRONG_STATUS,
        r.errorCode,
        'Checking out twice fails the second time'
      );
    }
  }

  @IsTest
  static void missingAndDuplicateIds() {
    Id loanId = loanIds(1)[0];
    System.runAs(TestDataFactory.staffUser()) {
      List<CheckoutService.Result> rs = CheckoutService.checkOut(
        new List<Id>{ null, loanId, loanId },
        'API'
      );
      Assert.areEqual(CheckoutService.NOT_FOUND, rs[0].errorCode);
      Assert.isTrue(rs[1].success);
      Assert.areEqual(CheckoutService.WRONG_STATUS, rs[2].errorCode);
    }
  }

  @IsTest
  static void checksOut200InOneCall() {
    List<Id> ids = loanIds(200);
    List<CheckoutService.Result> rs;
    Integer queries;
    System.runAs(TestDataFactory.staffUser()) {
      Test.startTest();
      rs = CheckoutService.checkOut(ids, 'API');
      queries = Limits.getQueries();
      Test.stopTest();
    }
    Integer ok = 0;
    for (CheckoutService.Result r : rs) {
      ok += r.success ? 1 : 0;
    }
    Assert.areEqual(200, ok);
    Assert.isTrue(
      queries <= 2,
      'Two locking queries, none in loops. Used: ' + queries
    );
    Assert.areEqual(
      200,
      [SELECT COUNT() FROM Loan__c WHERE Status__c = 'On Loan' WITH SYSTEM_MODE]
    );
  }

  @IsTest
  static void userWithoutPermissionGetsFriendlyError() {
    Id loanId = loanIds(1)[0];
    System.runAs(TestDataFactory.createUser('plain', new List<String>())) {
      CheckoutService.Result r = CheckoutService.checkOut(
        new List<Id>{ loanId },
        'API'
      )[0];
      Assert.areEqual(CheckoutService.NO_ACCESS, r.errorCode);
    }
  }
}
