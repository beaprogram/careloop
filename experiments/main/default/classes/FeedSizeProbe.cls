/**
 * Experiment: what happens when Apex downloads the whole recalls feed directly?
 * Writes one Integration_Log__c per run with the outcome and the heap limit of that context.
 */
public with sharing class FeedSizeProbe implements Queueable, Database.AllowsCallouts {
  public String parseMode;

  public FeedSizeProbe() {
    this.parseMode = null;
  }

  public FeedSizeProbe(String parseMode) {
    this.parseMode = parseMode;
  }
  public static final String FEED_URL = 'https://recalls-rappels.canada.ca/sites/default/files/opendata-donneesouvertes/HCRSAMOpenData.json';

  public void execute(QueueableContext ctx) {
    if (parseMode == null) {
      runNow('async');
    } else {
      runParse(parseMode);
    }
  }

  /** Downloads the feed, then parses it fully (untyped) or with the streaming JSONParser. */
  public static void runParse(String mode) {
    Integration_Log__c log = new Integration_Log__c(
      Correlation_Id__c = 'probe-parse-' +
        mode +
        '-' +
        String.valueOf(Datetime.now().getTime()),
      Operation__c = 'Feed parse probe (' + mode + ')',
      Attempt_Count__c = 1
    );
    Long started = System.currentTimeMillis();
    Integer medical = 0;
    Integer total = 0;
    try {
      HttpRequest req = new HttpRequest();
      req.setEndpoint(FEED_URL);
      req.setMethod('GET');
      req.setTimeout(120000);
      String body = new Http().send(req).getBody();
      Integer heapAfterDownload = Limits.getHeapSize();
      if (mode == 'untyped') {
        List<Object> rows = (List<Object>) JSON.deserializeUntyped(body);
        for (Object o : rows) {
          total++;
          if (
            (String) ((Map<String, Object>) o).get('Organization') ==
            'Medical devices'
          ) {
            medical++;
          }
        }
      } else {
        JSONParser parser = JSON.createParser(body);
        while (parser.nextToken() != null) {
          if (
            parser.getCurrentToken() == JSONToken.FIELD_NAME &&
            parser.getText() == 'Organization'
          ) {
            parser.nextToken();
            total++;
            if (parser.getText() == 'Medical devices') {
              medical++;
            }
          }
        }
      }
      log.Status__c = 'Succeeded';
      log.Records_Processed__c = medical;
      log.Message__c =
        'Parsed ' +
        total +
        ' records, ' +
        medical +
        ' medical devices, in ' +
        (System.currentTimeMillis() - started) +
        ' ms. heapAfterDownload=' +
        heapAfterDownload +
        ' heapUsed=' +
        Limits.getHeapSize() +
        ' heapLimit=' +
        Limits.getLimitHeapSize() +
        ' cpuUsed=' +
        Limits.getCpuTime() +
        ' cpuLimit=' +
        Limits.getLimitCpuTime();
    } catch (Exception e) {
      log.Status__c = 'Needs Attention';
      log.Error_Category__c = 'Parse Error';
      log.Message__c =
        e.getTypeName() +
        ': ' +
        e.getMessage() +
        ' after ' +
        (System.currentTimeMillis() - started) +
        ' ms, records seen=' +
        total +
        ' cpuUsed=' +
        Limits.getCpuTime() +
        ' heapLimit=' +
        Limits.getLimitHeapSize();
    }
    insert as system log;
  }

  public static void runNow(String mode) {
    Integration_Log__c log = new Integration_Log__c(
      Correlation_Id__c = 'probe-' +
        mode +
        '-' +
        String.valueOf(Datetime.now().getTime()),
      Operation__c = 'Feed size probe (' + mode + ')',
      Attempt_Count__c = 1
    );
    String limitInfo =
      ' heapLimit=' +
      Limits.getLimitHeapSize() +
      ' cpuLimit=' +
      Limits.getLimitCpuTime();
    Long started = System.currentTimeMillis();
    try {
      HttpRequest req = new HttpRequest();
      req.setEndpoint(FEED_URL);
      req.setMethod('GET');
      req.setTimeout(120000);
      HttpResponse res = new Http().send(req);
      Integer size = res.getBodyAsBlob().size();
      log.Status__c = 'Succeeded';
      log.Http_Status__c = res.getStatusCode();
      log.Message__c =
        'Received ' +
        size +
        ' bytes in ' +
        (System.currentTimeMillis() - started) +
        ' ms.' +
        limitInfo +
        ' heapUsed=' +
        Limits.getHeapSize();
    } catch (Exception e) {
      log.Status__c = 'Needs Attention';
      log.Error_Category__c = 'Client Error';
      log.Message__c =
        e.getTypeName() +
        ': ' +
        e.getMessage() +
        ' after ' +
        (System.currentTimeMillis() - started) +
        ' ms.' +
        limitInfo;
    }
    insert as system log;
  }
}
