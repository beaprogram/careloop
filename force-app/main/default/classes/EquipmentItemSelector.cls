/**
 * All SOQL for Equipment_Item__c. Queries run in user mode so sharing and field access apply.
 */
public inherited sharing class EquipmentItemSelector {
  /**
   * Locks the given items until the transaction ends. A second transaction asking for the
   * same rows waits here, then reads the status the first transaction committed.
   */
  public static Map<Id, Equipment_Item__c> selectForUpdate(Set<Id> itemIds) {
    return new Map<Id, Equipment_Item__c>(
      [
        SELECT Id, Name, Asset_Tag__c, Status__c, Equipment_Model__c
        FROM Equipment_Item__c
        WHERE Id IN :itemIds
        WITH USER_MODE
        FOR UPDATE
      ]
    );
  }

  public static List<Equipment_Item__c> search(
    String term,
    String category,
    String status,
    Integer maxRows
  ) {
    String likeTerm = '%' + (term == null ? '' : term.trim()) + '%';
    Integer rowLimit = (maxRows == null ||
      maxRows < 1 ||
      maxRows > 200)
      ? 50
      : maxRows;
    String wantedStatus = String.isBlank(status) ? 'Available' : status;
    if (String.isBlank(category)) {
      return [
        SELECT
          Id,
          Name,
          Asset_Tag__c,
          Serial_Number__c,
          Status__c,
          Equipment_Model__r.Name,
          Equipment_Model__r.Category__c
        FROM Equipment_Item__c
        WHERE
          Status__c = :wantedStatus
          AND (Asset_Tag__c LIKE :likeTerm
          OR Equipment_Model__r.Name LIKE :likeTerm)
        WITH USER_MODE
        ORDER BY Asset_Tag__c
        LIMIT :rowLimit
      ];
    }
    return [
      SELECT
        Id,
        Name,
        Asset_Tag__c,
        Serial_Number__c,
        Status__c,
        Equipment_Model__r.Name,
        Equipment_Model__r.Category__c
      FROM Equipment_Item__c
      WHERE
        Status__c = :wantedStatus
        AND Equipment_Model__r.Category__c = :category
        AND (Asset_Tag__c LIKE :likeTerm
        OR Equipment_Model__r.Name LIKE :likeTerm)
      WITH USER_MODE
      ORDER BY Asset_Tag__c
      LIMIT :rowLimit
    ];
  }

  /**
   * Exact lookup by serial number. Serial_Number__c is an External ID, so this uses an index
   * even with tens of thousands of items (docs/results/query-plan-after-2026-12-17.json).
   */
  public static List<Equipment_Item__c> bySerialNumbers(Set<String> serials) {
    if (serials == null || serials.isEmpty()) {
      return new List<Equipment_Item__c>();
    }
    return [
      SELECT
        Id,
        Asset_Tag__c,
        Serial_Number__c,
        Status__c,
        Equipment_Model__r.Name
      FROM Equipment_Item__c
      WHERE Serial_Number__c IN :serials
      WITH USER_MODE
      ORDER BY Serial_Number__c, Asset_Tag__c
      LIMIT 200
    ];
  }
}
