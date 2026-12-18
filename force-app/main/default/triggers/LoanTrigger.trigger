trigger LoanTrigger on Loan__c(before insert, before update) {
  LoanTriggerHandler.handle(Trigger.new, Trigger.oldMap, Trigger.operationType);
}
