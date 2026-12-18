/**
 * POST /services/apexrest/careloop/v1/reservations
 * Body: {"itemId": "...", "borrowerId": "...", "dueDate": "2027-01-31"}
 * 201 with {"loanId": "..."}; 409 when the item is no longer available; 400 for bad input.
 * Used by the concurrency test script in scripts/concurrency.
 */
@RestResource(urlMapping='/careloop/v1/reservations')
global with sharing class ReservationRestResource {
  global class ReservationResponse {
    public Boolean success;
    public String loanId;
    public String errorCode;
    public String message;
  }

  @HttpPost
  global static void reserve() {
    RestResponse res = RestContext.response;
    res.addHeader('Content-Type', 'application/json');
    ReservationResponse body = new ReservationResponse();
    try {
      Map<String, Object> input = (Map<String, Object>) JSON.deserializeUntyped(
        RestContext.request.requestBody.toString()
      );
      Id itemId = (Id) (String) input.get('itemId');
      Id borrowerId = (Id) (String) input.get('borrowerId');
      Date dueDate = input.get('dueDate') == null
        ? null
        : Date.valueOf((String) input.get('dueDate'));
      ReservationService.Result r = ReservationService.reserve(
        new List<ReservationService.Request>{
          new ReservationService.Request(itemId, borrowerId, dueDate, 'API')
        }
      )[0];
      body.success = r.success;
      body.loanId = r.loanId;
      body.errorCode = r.errorCode;
      body.message = r.message;
      if (r.success) {
        res.statusCode = 201;
      } else if (r.errorCode == ReservationService.ITEM_NOT_AVAILABLE) {
        res.statusCode = 409;
      } else if (r.errorCode == ReservationService.NO_ACCESS) {
        res.statusCode = 403;
      } else if (r.errorCode == ReservationService.ITEM_NOT_FOUND) {
        res.statusCode = 404;
      } else {
        res.statusCode = 400;
      }
    } catch (Exception e) {
      res.statusCode = 400;
      body.success = false;
      body.errorCode = 'BAD_REQUEST';
      body.message = 'Send JSON with itemId, borrowerId and an optional dueDate (YYYY-MM-DD).';
    }
    res.responseBody = Blob.valueOf(JSON.serialize(body, true));
  }
}
