/**
 * Calls recall-relay through the Recall_Relay Named Credential. The API key is added by the
 * Recall_Relay_Auth External Credential, so no secret is in code or metadata.
 * Contract: docs/relay-contract.md
 */
public with sharing class RecallRelayClient {
  public static final String BASE = 'callout:Recall_Relay';
  public static final Integer TIMEOUT_MS = 20000;
  private static final List<String> CONFIG_HINTS = new List<String>{
    'does not exist',
    'named credential',
    'external credential',
    'unknownhost',
    'unknown host',
    'unauthorized endpoint'
  };
  public static final String CORRELATION_HEADER = 'X-Correlation-Id';

  public class NoticeDto {
    public String nid;
    public String title;
    public String product;
    public String issue;
    public String category;
    public String recallClass;
    public String url;
    public String lastUpdated;
    public Boolean archived;
  }

  public class NoticePage {
    public List<NoticeDto> items;
    public String nextCursor;
    public Boolean hasMore;
  }

  /** A failed call. errorCategory matches Integration_Log__c.Error_Category__c values. */
  public class RelayException extends CareLoopException {
    public String errorCategory;
    public Integer httpStatus;
    public Integer retryAfterSeconds;
  }

  public static NoticePage fetchChanges(
    Date since,
    String cursor,
    Integer pageSize,
    String correlationId
  ) {
    String endpoint = BASE + '/api/v1/notices?limit=' + pageSize;
    if (since != null) {
      endpoint += '&since=' + String.valueOf(since);
    }
    if (String.isNotBlank(cursor)) {
      endpoint += '&cursor=' + EncodingUtil.urlEncode(cursor, 'UTF-8');
    }
    HttpRequest req = new HttpRequest();
    req.setEndpoint(endpoint);
    req.setMethod('GET');
    req.setTimeout(TIMEOUT_MS);
    req.setHeader('Accept', 'application/json');
    req.setHeader(CORRELATION_HEADER, correlationId);

    HttpResponse res;
    try {
      res = new Http().send(req);
    } catch (CalloutException e) {
      String msg = e.getMessage() == null ? '' : e.getMessage();
      throw error(
        calloutCategory(msg),
        null,
        null,
        'Relay call failed: ' + msg
      );
    }

    Integer status = res.getStatusCode();
    if (status == 200) {
      try {
        NoticePage page = (NoticePage) JSON.deserialize(
          res.getBody(),
          NoticePage.class
        );
        if (page == null || page.items == null) {
          throw error(
            'Parse Error',
            status,
            null,
            'Relay response had no items array.'
          );
        }
        return page;
      } catch (JSONException e) {
        throw error(
          'Parse Error',
          status,
          null,
          'Relay response was not valid JSON: ' + e.getMessage()
        );
      }
    }
    if (status == 429) {
      String retryAfter = res.getHeader('Retry-After');
      Integer seconds = (retryAfter != null && retryAfter.isNumeric())
        ? Integer.valueOf(retryAfter)
        : null;
      throw error(
        'Rate Limited',
        status,
        seconds,
        'Relay is rate limiting. Retry-After: ' + retryAfter
      );
    }
    if (status == 401 || status == 403) {
      throw error(
        'Configuration',
        status,
        null,
        'Relay rejected the API key. Check the Recall Relay Auth external credential.'
      );
    }
    if (status >= 500) {
      throw error(
        'Server Error',
        status,
        null,
        'Relay returned HTTP ' + status + '.'
      );
    }
    throw error(
      'Client Error',
      status,
      null,
      'Relay returned HTTP ' + status + ': ' + res.getBody().left(500)
    );
  }

  private static RelayException error(
    String category,
    Integer status,
    Integer retryAfter,
    String message
  ) {
    RelayException e = new RelayException(message);
    e.errorCategory = category;
    e.httpStatus = status;
    e.retryAfterSeconds = retryAfter;
    return e;
  }

  /**
   * A missing credential or an unknown host will not fix itself, so it is a Configuration error
   * (not retried). A timeout is retried. Anything else is treated as a temporary server problem.
   */
  @TestVisible
  static String calloutCategory(String message) {
    String msg = message == null ? '' : message.toLowerCase();
    if (msg.contains('timed out') || msg.contains('timeout')) {
      return 'Timeout';
    }
    for (String clue : CONFIG_HINTS) {
      if (msg.contains(clue)) {
        return 'Configuration';
      }
    }
    return 'Server Error';
  }
}
