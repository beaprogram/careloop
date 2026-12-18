/**
 * HttpCalloutMock for recall-relay. Returns a queue of responses in order, so tests can script
 * "500, then 429, then 200". Each step is one of: ok (the real captured page), page:<json>, nocredential,
 * 429, 500, 401, badjson, timeout. Records every request it received.
 */
@IsTest
public class RecallRelayMock implements HttpCalloutMock {
  public List<String> steps;
  public List<HttpRequest> requests = new List<HttpRequest>();

  public RecallRelayMock(List<String> steps) {
    this.steps = new List<String>(steps);
  }

  public static RecallRelayMock install(List<String> steps) {
    RecallRelayMock mock = new RecallRelayMock(steps);
    Test.setMock(HttpCalloutMock.class, mock);
    return mock;
  }

  public static String samplePage() {
    return [
        SELECT Body
        FROM StaticResource
        WHERE Name = 'RecallRelayPageSample'
        WITH SYSTEM_MODE
        LIMIT 1
      ]
      .Body.toString();
  }

  public static String pageJson(
    List<Map<String, Object>> items,
    String nextCursor
  ) {
    return JSON.serialize(
      new Map<String, Object>{
        'items' => items,
        'nextCursor' => nextCursor,
        'hasMore' => nextCursor != null
      }
    );
  }

  public static Map<String, Object> notice(
    String nid,
    String title,
    String lastUpdated
  ) {
    return new Map<String, Object>{
      'nid' => nid,
      'title' => title,
      'product' => title,
      'issue' => 'Performance',
      'category' => 'Physical medicine',
      'recallClass' => 'Type II',
      'url' => 'https://recalls-rappels.canada.ca/en/alert-recall/test-' + nid,
      'lastUpdated' => lastUpdated,
      'archived' => false
    };
  }

  public HttpResponse respond(HttpRequest req) {
    requests.add(req);
    String step = steps.isEmpty() ? 'ok' : steps.remove(0);
    HttpResponse res = new HttpResponse();
    res.setHeader('Content-Type', 'application/json');
    if (step == 'timeout') {
      throw new CalloutException('Read timed out');
    } else if (step == 'nocredential') {
      throw new CalloutException(
        'Field Recall_Relay_Auth.ApiKey does not exist. Check spelling.'
      );
    } else if (step == 'ok') {
      res.setStatusCode(200);
      res.setBody(samplePage());
    } else if (step.startsWith('page:')) {
      res.setStatusCode(200);
      res.setBody(step.substringAfter('page:'));
    } else if (step == 'badjson') {
      res.setStatusCode(200);
      res.setBody('{"items": [ not json');
    } else if (step == '429') {
      res.setStatusCode(429);
      res.setHeader('Retry-After', '30');
      res.setBody('{"errorCode":"SIMULATED_RATE_LIMIT"}');
    } else {
      res.setStatusCode(Integer.valueOf(step));
      res.setBody('{"errorCode":"ERROR"}');
    }
    return res;
  }
}
