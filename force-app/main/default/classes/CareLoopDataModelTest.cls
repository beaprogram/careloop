@IsTest
private class CareLoopDataModelTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    TestDataFactory.createItems(m.Id, 2, 'Available');
    TestDataFactory.createBorrowers(1);
  }

  private static Equipment_Item__c anyItem() {
    return [
      SELECT Id, Status__c
      FROM Equipment_Item__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
  }

  private static Contact anyBorrower() {
    return [SELECT Id FROM Contact WITH SYSTEM_MODE LIMIT 1];
  }

  private static String insertAndCatch(SObject record) {
    try {
      insert as system record;
    } catch (DmlException e) {
      return e.getMessage();
    }
    return null;
  }

  @IsTest
  static void safetyHoldNeedsReason() {
    Equipment_Item__c item = anyItem();
    item.Status__c = 'Safety Hold';
    Database.SaveResult result = Database.update(
      item,
      false,
      AccessLevel.SYSTEM_MODE
    );
    Assert.isFalse(
      result.isSuccess(),
      'Safety hold without reason should fail'
    );
    Assert.isTrue(
      result.getErrors()[0].getMessage().contains('hold reason'),
      result.getErrors()[0].getMessage()
    );

    item.Hold_Reason__c = 'Possible recall match confirmed by reviewer';
    Assert.isTrue(
      Database.update(item, false, AccessLevel.SYSTEM_MODE).isSuccess(),
      'Safety hold with reason should save'
    );
  }

  @IsTest
  static void onLoanNeedsDueDate() {
    // The trigger fills a missing due date on status change, so the rule guards later edits.
    Loan__c loan = TestDataFactory.newLoan(
      anyItem().Id,
      anyBorrower().Id,
      'On Loan'
    );
    insert as system loan;
    Assert.isNotNull(
      [SELECT Due_Date__c FROM Loan__c WHERE Id = :loan.Id WITH SYSTEM_MODE]
      .Due_Date__c,
      'Trigger sets a due date'
    );
    loan.Due_Date__c = null;
    Database.SaveResult result = Database.update(
      loan,
      false,
      AccessLevel.SYSTEM_MODE
    );
    Assert.isFalse(
      result.isSuccess(),
      'Clearing the due date of an On Loan loan should fail'
    );
    Assert.isTrue(
      result.getErrors()[0].getMessage().contains('needs a due date'),
      result.getErrors()[0].getMessage()
    );
  }

  @IsTest
  static void dueDateCannotBeBeforeCheckout() {
    Loan__c loan = TestDataFactory.newLoan(
      anyItem().Id,
      anyBorrower().Id,
      'On Loan'
    );
    loan.Checked_Out_On__c = Datetime.now();
    loan.Due_Date__c = Date.today().addDays(-1);
    String message = insertAndCatch(loan);
    Assert.isNotNull(message, 'Due date before checkout should fail');
    Assert.isTrue(message.contains('cannot be before'), message);
  }

  @IsTest
  static void returnedNeedsReturnDate() {
    Loan__c loan = TestDataFactory.newLoan(
      anyItem().Id,
      anyBorrower().Id,
      'Returned'
    );
    insert as system loan;
    loan.Returned_On__c = null;
    Database.SaveResult result = Database.update(
      loan,
      false,
      AccessLevel.SYSTEM_MODE
    );
    Assert.isFalse(
      result.isSuccess(),
      'Clearing the return date of a returned loan should fail'
    );
  }

  @IsTest
  static void itemOnLoanCannotChange() {
    List<Equipment_Item__c> items = [
      SELECT Id
      FROM Equipment_Item__c
      WITH SYSTEM_MODE
    ];
    Loan__c loan = TestDataFactory.newLoan(
      items[0].Id,
      anyBorrower().Id,
      'Reserved'
    );
    insert as system loan;
    loan.Equipment_Item__c = items[1].Id;
    Database.SaveResult result = Database.update(
      loan,
      false,
      AccessLevel.SYSTEM_MODE
    );
    Assert.isFalse(result.isSuccess(), 'Changing the item should fail');
  }

  @IsTest
  static void assetTagIsUnique() {
    Equipment_Item__c existing = [
      SELECT Asset_Tag__c, Equipment_Model__c
      FROM Equipment_Item__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    Equipment_Item__c dup = new Equipment_Item__c(
      Equipment_Model__c = existing.Equipment_Model__c,
      Asset_Tag__c = existing.Asset_Tag__c
    );
    Assert.isNotNull(insertAndCatch(dup), 'Duplicate asset tag should fail');
  }

  @IsTest
  static void overdueFormula() {
    Loan__c loan = TestDataFactory.newLoan(
      anyItem().Id,
      anyBorrower().Id,
      'On Loan'
    );
    loan.Checked_Out_On__c = Datetime.now().addDays(-40);
    loan.Due_Date__c = Date.today().addDays(-2);
    insert as system loan;
    Loan__c saved = [
      SELECT Is_Overdue__c
      FROM Loan__c
      WHERE Id = :loan.Id
      WITH SYSTEM_MODE
    ];
    Assert.isTrue(saved.Is_Overdue__c, 'Loan past due date should be overdue');
  }

  @IsTest
  static void defaultPolicyIsDeployed() {
    Assert.isTrue(
      LoanPolicySelector.loanLengthDays() > 0,
      'Loan length should be positive'
    );
    Assert.isTrue(
      LoanPolicySelector.matchThreshold() > 0,
      'Match threshold should be positive'
    );
    Assert.isTrue(
      LoanPolicySelector.maxCalloutAttempts() > 0,
      'Max attempts should be positive'
    );
  }

  @IsTest
  static void staffPermissionSetCanCreateLoans() {
    User staff = TestDataFactory.staffUser();
    Id itemId = anyItem().Id;
    Id borrowerId = anyBorrower().Id;
    System.runAs(staff) {
      Loan__c loan = TestDataFactory.newLoan(itemId, borrowerId, 'Reserved');
      loan.Due_Date__c = Date.today().addDays(10);
      Database.SaveResult result = Database.insert(loan, AccessLevel.USER_MODE);
      Assert.isTrue(
        result.isSuccess(),
        'Staff should be able to create a loan'
      );
      List<Loan__c> visible = [
        SELECT Id, Due_Date__c
        FROM Loan__c
        WITH USER_MODE
      ];
      Assert.areEqual(1, visible.size(), 'Staff should read loans');
    }
  }

  @IsTest
  static void userWithoutPermissionSetCannotCreateLoans() {
    User plain = TestDataFactory.createUser('plain', new List<String>());
    Id itemId = anyItem().Id;
    Id borrowerId = anyBorrower().Id;
    System.runAs(plain) {
      Loan__c loan = TestDataFactory.newLoan(itemId, borrowerId, 'Reserved');
      Boolean blocked = false;
      try {
        Database.insert(loan, AccessLevel.USER_MODE);
      } catch (Exception e) {
        blocked = true;
      }
      Assert.isTrue(
        blocked,
        'A user without CareLoop Staff should not create loans'
      );
    }
  }
}
