/**
 * Stamps loan dates when the status changes. Runs in before triggers, so the stamped fields are
 * set by the platform rather than by the user's DML input. No SOQL or DML here.
 */
public with sharing class LoanTriggerHandler {
  public static void handle(
    List<Loan__c> newLoans,
    Map<Id, Loan__c> oldMap,
    System.TriggerOperation op
  ) {
    switch on op {
      when BEFORE_INSERT {
        stampDates(newLoans, null);
      }
      when BEFORE_UPDATE {
        stampDates(newLoans, oldMap);
      }
      when else {
        return;
      }
    }
  }

  private static void stampDates(List<Loan__c> loans, Map<Id, Loan__c> oldMap) {
    Datetime now = Datetime.now();
    Integer days;
    for (Loan__c loan : loans) {
      Loan__c old = oldMap == null ? null : oldMap.get(loan.Id);
      Boolean statusChanged = old == null || old.Status__c != loan.Status__c;
      if (!statusChanged) {
        continue;
      }
      if (loan.Status__c == 'Reserved' && loan.Reserved_On__c == null) {
        loan.Reserved_On__c = now;
      }
      if (loan.Status__c == 'On Loan' && loan.Checked_Out_On__c == null) {
        loan.Checked_Out_On__c = now;
      }
      if (loan.Status__c == 'Returned' && loan.Returned_On__c == null) {
        loan.Returned_On__c = now;
      }
      if (
        (loan.Status__c == 'Reserved' || loan.Status__c == 'On Loan') &&
        loan.Due_Date__c == null
      ) {
        if (days == null) {
          days = LoanPolicySelector.loanLengthDays();
        }
        loan.Due_Date__c = Date.today().addDays(days);
      }
    }
  }
}
