@IsTest
private class LoanCheckoutControllerTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Bayside Home',
      'Adjustable Bath Seat',
      'Bath Seat'
    );
    List<Equipment_Item__c> items = TestDataFactory.createItems(
      m.Id,
      2,
      'Reserved'
    );
    Contact b = TestDataFactory.createBorrowers(1)[0];
    insert as system new List<Loan__c>{
      TestDataFactory.newLoan(items[0].Id, b.Id, 'Reserved'),
      TestDataFactory.newLoan(items[1].Id, b.Id, 'Reserved')
    };
  }

  private static Boolean hasMessage(ApexPages.Severity severity) {
    for (ApexPages.Message m : ApexPages.getMessages()) {
      if (m.getSeverity() == severity) {
        return true;
      }
    }
    return false;
  }

  @IsTest
  static void checkOutReturnAndCancelFromPage() {
    Test.setCurrentPage(Page.LoanCheckout);
    System.runAs(TestDataFactory.staffUser()) {
      LoanCheckoutController ctrl = new LoanCheckoutController();
      Assert.areEqual(2, ctrl.reservedLoans.size());
      Assert.areEqual(0, ctrl.activeLoans.size());

      ctrl.selectedLoanId = ctrl.reservedLoans[0].Id;
      ctrl.checkOut();
      Assert.isTrue(hasMessage(ApexPages.Severity.CONFIRM));
      Assert.areEqual(1, ctrl.reservedLoans.size());
      Assert.areEqual(1, ctrl.activeLoans.size());

      ctrl.selectedLoanId = ctrl.activeLoans[0].Id;
      ctrl.returnLoan();
      Assert.areEqual(0, ctrl.activeLoans.size());

      ctrl.selectedLoanId = ctrl.reservedLoans[0].Id;
      ctrl.cancelReservation();
      Assert.areEqual(0, ctrl.reservedLoans.size());
    }
    Assert.areEqual(
      'Visualforce',
      [
        SELECT Checkout_Channel__c
        FROM Loan__c
        WHERE Status__c = 'Returned'
        WITH SYSTEM_MODE
      ]
      .Checkout_Channel__c
    );
  }

  @IsTest
  static void searchFiltersByAssetTag() {
    Test.setCurrentPage(Page.LoanCheckout);
    System.runAs(TestDataFactory.staffUser()) {
      LoanCheckoutController ctrl = new LoanCheckoutController();
      ctrl.searchTerm = ctrl.reservedLoans[0].Equipment_Item__r.Asset_Tag__c;
      ctrl.search();
      Assert.areEqual(1, ctrl.reservedLoans.size());
      ctrl.searchTerm = 'no such tag';
      ctrl.search();
      Assert.areEqual(0, ctrl.reservedLoans.size());
    }
  }

  @IsTest
  static void errorShownForStaleRow() {
    Test.setCurrentPage(Page.LoanCheckout);
    System.runAs(TestDataFactory.staffUser()) {
      LoanCheckoutController ctrl = new LoanCheckoutController();
      Id loanId = ctrl.reservedLoans[0].Id;
      CheckoutService.cancel(new List<Id>{ loanId });
      ctrl.selectedLoanId = loanId;
      ctrl.checkOut();
      Assert.isTrue(
        hasMessage(ApexPages.Severity.ERROR),
        'Stale row shows an error, not an exception'
      );
    }
  }

  @IsTest
  static void userWithoutPermissionSeesMessage() {
    Test.setCurrentPage(Page.LoanCheckout);
    System.runAs(TestDataFactory.createUser('plain', new List<String>())) {
      LoanCheckoutController ctrl = new LoanCheckoutController();
      Assert.areEqual(0, ctrl.reservedLoans.size());
      Assert.isTrue(hasMessage(ApexPages.Severity.ERROR));
    }
  }
}
