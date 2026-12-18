/**
 * Apex for the new checkout (Lightning web component loanCheckout) and for checkoutRouter, which
 * decides per user whether they get the new component or the legacy Visualforce page.
 * All business rules stay in CheckoutService, shared with the Visualforce page.
 */
public with sharing class CheckoutLwcController {
  public static final String SWITCH_PERMISSION = 'CareLoop_LWC_Checkout';
  public static final String CHANNEL = 'Lightning Console';
  private static final String NO_ACCESS = 'You do not have access to loans. Ask an admin for the CareLoop Staff permission set.';

  public class Access {
    @AuraEnabled
    public Boolean useLwc;
    @AuraEnabled
    public String legacyUrl;
  }

  public class LoanRow {
    @AuraEnabled
    public Id id;
    @AuraEnabled
    public String name;
    @AuraEnabled
    public String assetTag;
    @AuraEnabled
    public String modelName;
    @AuraEnabled
    public String borrowerName;
    @AuraEnabled
    public Date dueDate;
    @AuraEnabled
    public Boolean isOverdue;
    @AuraEnabled
    public String agreementUrl;
  }

  public class Loans {
    @AuraEnabled
    public List<LoanRow> reserved = new List<LoanRow>();
    @AuraEnabled
    public List<LoanRow> active = new List<LoanRow>();
  }

  public class ActionResult {
    @AuraEnabled
    public Boolean success;
    @AuraEnabled
    public String errorCode;
    @AuraEnabled
    public String message;
  }

  /** The migration switch. Not cacheable, so removing the permission takes effect on reload. */
  @AuraEnabled
  public static Access getAccess() {
    Access a = new Access();
    a.useLwc = FeatureManagement.checkPermission(SWITCH_PERMISSION);
    a.legacyUrl = '/apex/LoanCheckout';
    return a;
  }

  @AuraEnabled
  public static Loans getLoans(String term) {
    Loans result = new Loans();
    try {
      for (Loan__c l : LoanSelector.byStatus('Reserved', term, 50)) {
        result.reserved.add(toRow(l));
      }
      for (Loan__c l : LoanSelector.byStatus('On Loan', term, 50)) {
        result.active.add(toRow(l));
      }
    } catch (QueryException e) {
      throw auraError(NO_ACCESS);
    }
    return result;
  }

  @AuraEnabled
  public static ActionResult checkOut(Id loanId) {
    return toResult(
      CheckoutService.checkOut(new List<Id>{ loanId }, CHANNEL)[0]
    );
  }

  @AuraEnabled
  public static ActionResult returnLoan(Id loanId) {
    return toResult(CheckoutService.returnLoans(new List<Id>{ loanId })[0]);
  }

  @AuraEnabled
  public static ActionResult cancelReservation(Id loanId) {
    return toResult(CheckoutService.cancel(new List<Id>{ loanId })[0]);
  }

  private static LoanRow toRow(Loan__c l) {
    LoanRow r = new LoanRow();
    r.id = l.Id;
    r.name = l.Name;
    r.assetTag = l.Equipment_Item__r.Asset_Tag__c;
    r.modelName = l.Equipment_Item__r.Equipment_Model__r.Name;
    r.borrowerName = l.Borrower__r.Name;
    r.dueDate = l.Due_Date__c;
    r.isOverdue = l.Is_Overdue__c == true;
    r.agreementUrl = '/apex/LoanAgreementPdf?id=' + l.Id;
    return r;
  }

  private static ActionResult toResult(CheckoutService.Result r) {
    ActionResult a = new ActionResult();
    a.success = r.success;
    a.errorCode = r.errorCode;
    a.message = r.message;
    return a;
  }

  private static AuraHandledException auraError(String message) {
    AuraHandledException e = new AuraHandledException(message);
    e.setMessage(message);
    return e;
  }
}
