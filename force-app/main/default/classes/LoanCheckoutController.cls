/**
 * Controller for the legacy Visualforce page LoanCheckout. Kept deliberately simple: it is the
 * "before" side of the Visualforce to LWC migration. All rules live in CheckoutService.
 */
public with sharing class LoanCheckoutController {
  public String searchTerm { get; set; }
  public Id selectedLoanId { get; set; }
  public List<Loan__c> reservedLoans { get; private set; }
  public List<Loan__c> activeLoans { get; private set; }

  public LoanCheckoutController() {
    refresh();
  }

  public PageReference search() {
    refresh();
    return null;
  }

  public PageReference checkOut() {
    return report(
      CheckoutService.checkOut(new List<Id>{ selectedLoanId }, 'Visualforce')
    );
  }

  public PageReference returnLoan() {
    return report(CheckoutService.returnLoans(new List<Id>{ selectedLoanId }));
  }

  public PageReference cancelReservation() {
    return report(CheckoutService.cancel(new List<Id>{ selectedLoanId }));
  }

  private PageReference report(List<CheckoutService.Result> results) {
    for (CheckoutService.Result r : results) {
      ApexPages.addMessage(
        new ApexPages.Message(
          r.success ? ApexPages.Severity.CONFIRM : ApexPages.Severity.ERROR,
          r.message
        )
      );
    }
    refresh();
    return null;
  }

  private void refresh() {
    try {
      reservedLoans = LoanSelector.byStatus('Reserved', searchTerm, 50);
      activeLoans = LoanSelector.byStatus('On Loan', searchTerm, 50);
    } catch (QueryException e) {
      reservedLoans = new List<Loan__c>();
      activeLoans = new List<Loan__c>();
      ApexPages.addMessage(
        new ApexPages.Message(
          ApexPages.Severity.ERROR,
          'You do not have access to loans. Ask an admin for the CareLoop Staff permission set.'
        )
      );
    }
  }
}
