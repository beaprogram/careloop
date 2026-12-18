/**
 * Runs after every RecallSyncJob. If the job died with an unhandled exception (for example an
 * Apex limit), the log would otherwise stay "Queued" forever; this marks it "Needs Attention".
 * System mode: the log is background data that people only read.
 */
public with sharing class RecallSyncFinalizer implements Finalizer {
  private final Id logId;

  public RecallSyncFinalizer(Id logId) {
    this.logId = logId;
  }

  public void execute(FinalizerContext context) {
    if (context.getResult() != ParentJobResult.UNHANDLED_EXCEPTION) {
      return;
    }
    Exception e = context.getException();
    update as system new Integration_Log__c(
      Id = logId,
      Status__c = 'Needs Attention',
      Error_Category__c = 'Server Error',
      Next_Attempt_At__c = null,
      Message__c = ('The sync job stopped unexpectedly: ' +
        (e == null
          ? 'unknown error'
          : e.getTypeName() + ': ' + e.getMessage()) +
        ' Notices already imported are kept. Start a new run after fixing the cause.')
        .left(32000)
    );
  }
}
