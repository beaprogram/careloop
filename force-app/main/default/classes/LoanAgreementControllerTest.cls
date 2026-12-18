@IsTest
private class LoanAgreementControllerTest {
  @IsTest
  static void loadsTheLoanAndPolicyTerms() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    Equipment_Item__c item = TestDataFactory.createItems(
      m.Id,
      1,
      'Available'
    )[0];
    Contact b = TestDataFactory.createBorrowers(1)[0];
    Loan__c loan = TestDataFactory.newLoan(item.Id, b.Id, 'Reserved');
    insert as system loan;
    LoanAgreementController c;
    System.runAs(TestDataFactory.staffUser()) {
      Test.setCurrentPage(Page.LoanAgreementPdf);
      c = new LoanAgreementController(new ApexPages.StandardController(loan));
    }
    Assert.isTrue(c.getHasLoan());
    Assert.areEqual(
      b.Id,
      [SELECT Borrower__c FROM Loan__c WHERE Id = :loan.Id WITH SYSTEM_MODE]
      .Borrower__c
    );
    Assert.areEqual('Synthetic Borrower 0', c.loan.Borrower__r.Name);
    Assert.areEqual(LoanPolicySelector.loanLengthDays(), c.loanLengthDays);
    Assert.isNotNull(c.generatedOn);
  }

  @IsTest
  static void userWhoCannotSeeTheLoanGetsNoData() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    Equipment_Item__c item = TestDataFactory.createItems(
      m.Id,
      1,
      'Available'
    )[0];
    Contact b = TestDataFactory.createBorrowers(1)[0];
    Loan__c loan = TestDataFactory.newLoan(item.Id, b.Id, 'Reserved');
    insert as system loan;
    System.runAs(TestDataFactory.createUser('noperm', new List<String>())) {
      LoanAgreementController c = new LoanAgreementController(
        new ApexPages.StandardController(loan)
      );
      Assert.isFalse(c.getHasLoan());
    }
  }
}
