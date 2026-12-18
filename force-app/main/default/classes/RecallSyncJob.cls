/**
 * Background recall sync: fetches pages of changes from the relay, one page per job, and records
 * everything in one Integration_Log__c row per run (found by its correlation ID).
 *
 * Failure handling:
 *   - Timeout, Rate Limited and Server Error are retried with a delay: the relay's Retry-After if
 *     it sent one, otherwise 1, 2, 4 minutes (Queueable delays are capped at 10 minutes).
 *   - Attempts per page are limited by Loan_Policy__mdt.Max_Callout_Attempts__c. After the last
 *     attempt the log becomes "Needs Attention" and nothing more is queued.
 *   - Configuration (401, 403), Client Error and Parse Error are not retried: they need a person.
 *   - Any unhandled exception (for example a limit) is caught by RecallSyncFinalizer, which marks
 *     the log "Needs Attention".
 * Imports are duplicate-safe because notices are upserted on NID, so a retried page is harmless.
 * Only one run can be active at a time.
 */
public with sharing class RecallSyncJob implements Queueable, Database.AllowsCallouts {
  public static final String OPERATION = 'Recall sync';
  public static final Integer PAGE_SIZE = 50;
  public static final Integer MAX_PAGES_PER_RUN = 40;
  public static final Integer MAX_DELAY_MINUTES = 10;
  private static final Set<String> RETRYABLE = new Set<String>{
    'Timeout',
    'Rate Limited',
    'Server Error'
  };
  private static final Set<String> ACTIVE = new Set<String>{
    'Queued',
    'Running',
    'Retrying'
  };

  @TestVisible
  private static List<Integer> delaysQueuedInTest = new List<Integer>();

  private final Id logId;
  private final Integer pagesDone;

  public RecallSyncJob(Id logId, Integer pagesDone) {
    this.logId = logId;
    this.pagesDone = pagesDone == null ? 0 : pagesDone;
  }

  /** Starts a run unless one is already active. Returns the log of the active or new run. */
  public static Id start() {
    List<Integration_Log__c> active = [
      SELECT Id
      FROM Integration_Log__c
      WHERE
        Operation__c = :OPERATION
        AND Status__c IN :ACTIVE
        AND LastModifiedDate = LAST_N_DAYS:1
      WITH SYSTEM_MODE
      ORDER BY CreatedDate DESC
      LIMIT 1
    ];
    if (!active.isEmpty()) {
      return active[0].Id;
    }
    Integration_Log__c log = RecallSyncService.newLog(
      OPERATION,
      RecallSyncService.defaultSince()
    );
    RecallSyncService.saveLog(log);
    enqueue(new RecallSyncJob(log.Id, 0), 0);
    return log.Id;
  }

  public void execute(QueueableContext context) {
    System.attachFinalizer(new RecallSyncFinalizer(logId));
    Integration_Log__c log = load(logId);
    if (log == null || !ACTIVE.contains(log.Status__c)) {
      return; // Finished or stopped by a person: a late duplicate job does nothing.
    }
    // The callout comes before any DML in this transaction, as Apex requires.
    RecallSyncService.PageOutcome outcome = RecallSyncService.syncPage(
      log.Since__c,
      log.Cursor__c,
      PAGE_SIZE,
      log.Correlation_Id__c
    );
    log.Attempt_Count__c =
      (log.Attempt_Count__c == null ? 0 : log.Attempt_Count__c) + 1;
    if (outcome.success) {
      onSuccess(log, outcome);
    } else {
      onFailure(log, outcome.error);
    }
  }

  private void onSuccess(
    Integration_Log__c log,
    RecallSyncService.PageOutcome outcome
  ) {
    log.Records_Processed__c =
      (log.Records_Processed__c == null ? 0 : log.Records_Processed__c) +
      outcome.imported;
    log.Attempt_Count__c = 0;
    log.Error_Category__c = 'None';
    log.Http_Status__c = 200;
    log.Next_Attempt_At__c = null;
    Integer pages = pagesDone + 1;
    Boolean more = outcome.hasMore && String.isNotBlank(outcome.nextCursor);
    if (more && pages < MAX_PAGES_PER_RUN) {
      log.Cursor__c = outcome.nextCursor;
      log.Status__c = 'Queued';
      log.Message__c = pages + ' pages imported so far.';
      RecallSyncService.saveLog(log);
      enqueue(new RecallSyncJob(log.Id, pages), 0);
      return;
    }
    log.Cursor__c = null;
    log.Status__c = 'Succeeded';
    log.Message__c =
      pages +
      ' pages imported.' +
      (more
        ? ' Stopped at the ' +
          MAX_PAGES_PER_RUN +
          ' page limit; the next run continues from the newest notice date.'
        : '');
    RecallSyncService.saveLog(log);
  }

  private void onFailure(
    Integration_Log__c log,
    RecallRelayClient.RelayException error
  ) {
    String category = error == null ||
      error.errorCategory == null
      ? 'Server Error'
      : error.errorCategory;
    Integer attempts = log.Attempt_Count__c.intValue();
    Integer maxAttempts = LoanPolicySelector.maxCalloutAttempts();
    log.Error_Category__c = category;
    log.Http_Status__c = error == null ? null : error.httpStatus;
    String detail = error == null ? '' : error.getMessage();
    if (RETRYABLE.contains(category) && attempts < maxAttempts) {
      Integer delay = retryDelayMinutes(
        attempts,
        error == null ? null : error.retryAfterSeconds
      );
      log.Status__c = 'Retrying';
      log.Next_Attempt_At__c = Datetime.now().addMinutes(delay);
      log.Message__c = ('Attempt ' +
        attempts +
        ' of ' +
        maxAttempts +
        ' failed: ' +
        detail +
        ' Retrying in ' +
        delay +
        (delay == 1 ? ' minute.' : ' minutes.'))
        .left(32000);
      RecallSyncService.saveLog(log);
      enqueue(new RecallSyncJob(log.Id, pagesDone), delay);
      return;
    }
    log.Status__c = 'Needs Attention';
    log.Next_Attempt_At__c = null;
    String why = RETRYABLE.contains(category)
      ? 'Gave up after ' + attempts + ' attempts.'
      : 'Not retried (' + category + '): this needs a person to fix it.';
    log.Message__c = (why +
      ' Last error: ' +
      detail +
      ' See the CareLoop runbook, entries RB-007 and RB-008, for what to check.')
      .left(32000);
    RecallSyncService.saveLog(log);
  }

  /** Retry-After from the relay wins; otherwise 1, 2, 4... minutes. Always 1 to 10 minutes. */
  @TestVisible
  static Integer retryDelayMinutes(Integer attempt, Integer retryAfterSeconds) {
    Integer minutes;
    if (retryAfterSeconds != null && retryAfterSeconds > 0) {
      minutes = (Integer) Math.ceil(retryAfterSeconds / 60.0);
    } else {
      minutes = (Integer) Math.pow(2, Math.max(attempt, 1) - 1);
    }
    return Math.max(1, Math.min(minutes, MAX_DELAY_MINUTES));
  }

  private static Integration_Log__c load(Id logId) {
    List<Integration_Log__c> rows = [
      SELECT
        Id,
        Status__c,
        Since__c,
        Cursor__c,
        Correlation_Id__c,
        Attempt_Count__c,
        Records_Processed__c
      FROM Integration_Log__c
      WHERE Id = :logId
      WITH SYSTEM_MODE
    ];
    return rows.isEmpty() ? null : rows[0];
  }

  private static void enqueue(RecallSyncJob job, Integer delayMinutes) {
    // Tests cannot chain one Queueable from another, so tests record the delay instead.
    if (Test.isRunningTest() && System.isQueueable()) {
      delaysQueuedInTest.add(delayMinutes);
      return;
    }
    AsyncOptions options = new AsyncOptions();
    if (delayMinutes > 0) {
      options.MinimumQueueableDelayInMinutes = delayMinutes;
    }
    System.enqueueJob(job, options);
  }
}
