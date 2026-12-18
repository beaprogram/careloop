/**
 * All SOQL for Loan__c. User mode, so sharing and field access apply.
 */
public inherited sharing class LoanSelector {
  public static Map<Id, Loan__c> selectForUpdate(Set<Id> loanIds) {
    return new Map<Id, Loan__c>(
      [
        SELECT Id, Name, Status__c, Equipment_Item__c, Borrower__c, Due_Date__c
        FROM Loan__c
        WHERE Id IN :loanIds
        WITH USER_MODE
        FOR UPDATE
      ]
    );
  }

  /** Loans in one status, filtered by asset tag or borrower name, oldest due date first. */
  public static List<Loan__c> byStatus(
    String status,
    String term,
    Integer maxRows
  ) {
    String likeTerm = '%' + (term == null ? '' : term.trim()) + '%';
    Integer rowLimit = (maxRows == null ||
      maxRows < 1 ||
      maxRows > 200)
      ? 50
      : maxRows;
    return [
      SELECT
        Id,
        Name,
        Status__c,
        Due_Date__c,
        Is_Overdue__c,
        Reserved_On__c,
        Checked_Out_On__c,
        Equipment_Item__c,
        Equipment_Item__r.Asset_Tag__c,
        Equipment_Item__r.Equipment_Model__r.Name,
        Borrower__c,
        Borrower__r.Name
      FROM Loan__c
      WHERE
        Status__c = :status
        AND (Equipment_Item__r.Asset_Tag__c LIKE :likeTerm
        OR Borrower__r.Name LIKE :likeTerm)
      WITH USER_MODE
      ORDER BY Due_Date__c ASC NULLS LAST, Name
      LIMIT :rowLimit
    ];
  }
}
