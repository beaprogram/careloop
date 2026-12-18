/**
 * Extension for the printable loan agreement (LoanAgreementPdf, rendered as PDF).
 * The terms are invented demo text, not a legal document.
 */
public with sharing class LoanAgreementController {
  public Loan__c loan { get; private set; }
  public Integer loanLengthDays { get; private set; }
  public String generatedOn { get; private set; }

  public LoanAgreementController(ApexPages.StandardController controller) {
    Id loanId = controller.getId();
    List<Loan__c> rows = new List<Loan__c>();
    try {
      rows = [
        SELECT
          Id,
          Name,
          Status__c,
          Due_Date__c,
          Reserved_On__c,
          Checked_Out_On__c,
          Borrower__r.Name,
          Equipment_Item__r.Asset_Tag__c,
          Equipment_Item__r.Serial_Number__c,
          Equipment_Item__r.Equipment_Model__r.Name
        FROM Loan__c
        WHERE Id = :loanId
        WITH USER_MODE
      ];
    } catch (QueryException e) {
      // No access to loans: the page shows its "not found or no access" text.
      rows.clear();
    }
    loan = rows.isEmpty() ? null : rows[0];
    loanLengthDays = LoanPolicySelector.loanLengthDays();
    generatedOn = Datetime.now().format('yyyy-MM-dd HH:mm z');
  }

  public Boolean getHasLoan() {
    return loan != null;
  }
}
