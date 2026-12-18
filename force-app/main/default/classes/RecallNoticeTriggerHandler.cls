/**
 * After notices are imported or their text changes, look for possible model matches.
 */
public with sharing class RecallNoticeTriggerHandler {
  public static void handle(
    List<Recall_Notice__c> notices,
    Map<Id, Recall_Notice__c> oldMap,
    System.TriggerOperation op
  ) {
    Set<Id> toMatch = new Set<Id>();
    for (Recall_Notice__c n : notices) {
      Recall_Notice__c old = oldMap == null ? null : oldMap.get(n.Id);
      if (
        old == null ||
        old.Title__c != n.Title__c ||
        old.Product__c != n.Product__c ||
        old.Archived__c != n.Archived__c
      ) {
        toMatch.add(n.Id);
      }
    }
    if (
      op == System.TriggerOperation.AFTER_INSERT ||
      op == System.TriggerOperation.AFTER_UPDATE
    ) {
      RecallMatchService.matchNotices(toMatch);
    }
  }
}
