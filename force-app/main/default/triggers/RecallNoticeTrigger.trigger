trigger RecallNoticeTrigger on Recall_Notice__c(after insert, after update) {
  RecallNoticeTriggerHandler.handle(
    Trigger.new,
    Trigger.oldMap,
    Trigger.operationType
  );
}
