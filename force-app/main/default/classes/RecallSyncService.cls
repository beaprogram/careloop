/**
 * Fetches one page of recall changes from the relay, imports it and records the run in
 * Integration_Log__c. The Queueable job (RecallSyncJob) builds retries and paging on top of this.
 *
 * System mode for Integration_Log__c: logs are written by background jobs and are read-only for
 * people, so the write must not depend on who started the job.
 */
public with sharing class RecallSyncService {
  public class PageOutcome {
    public Boolean success = false;
    public Integer imported = 0;
    public String nextCursor;
    public Boolean hasMore = false;
    public RecallRelayClient.RelayException error;
  }

  public static Date defaultSince() {
    AggregateResult[] latest = [
      SELECT MAX(Last_Updated__c) maxDate
      FROM Recall_Notice__c
      WHERE Last_Updated__c != NULL
      WITH SYSTEM_MODE
    ];
    Date maxDate = (Date) latest[0].get('maxDate');
    // Same-day updates are fetched again on purpose; the upsert on NID makes that harmless.
    return maxDate != null ? maxDate : Date.today().addYears(-2);
  }

  public static PageOutcome syncPage(
    Date since,
    String cursor,
    Integer pageSize,
    String correlationId
  ) {
    PageOutcome outcome = new PageOutcome();
    try {
      RecallRelayClient.NoticePage page = RecallRelayClient.fetchChanges(
        since,
        cursor,
        pageSize,
        correlationId
      );
      RecallImportService.ImportResult result = RecallImportService.importNotices(
        page.items
      );
      outcome.success = result.failed == 0;
      outcome.imported = result.created + result.updated;
      outcome.nextCursor = page.nextCursor;
      outcome.hasMore = page.hasMore == true;
      if (result.failed > 0) {
        RecallRelayClient.RelayException e = new RecallRelayClient.RelayException(
          String.join(result.errors, '; ').left(30000)
        );
        e.errorCategory = 'Parse Error';
        outcome.error = e;
      }
    } catch (RecallRelayClient.RelayException e) {
      outcome.error = e;
    }
    return outcome;
  }

  public static Integration_Log__c newLog(String operation, Date since) {
    return new Integration_Log__c(
      Correlation_Id__c = newCorrelationId(),
      Operation__c = operation,
      Status__c = 'Queued',
      Attempt_Count__c = 0,
      Since__c = since,
      Error_Category__c = 'None',
      Records_Processed__c = 0
    );
  }

  public static String newCorrelationId() {
    Blob b = Crypto.generateAesKey(128);
    String h = EncodingUtil.convertToHex(b);
    return h.substring(0, 8) +
      '-' +
      h.substring(8, 12) +
      '-' +
      h.substring(12, 16) +
      '-' +
      h.substring(16, 20) +
      '-' +
      h.substring(20, 32);
  }

  public static void saveLog(Integration_Log__c log) {
    upsert as system log;
  }
}
