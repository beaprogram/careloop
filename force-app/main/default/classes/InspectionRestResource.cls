/**
 * POST /services/apexrest/careloop/v1/inspections
 * Body: {"messageId": "...", "assetTag": "CL-0001", "inspectedAt": "2026-12-17T14:30:00Z",
 *        "result": "Pass" | "Fail" | "Needs Repair", "notes": "...", "inspectorRef": "..."}
 *
 * 201 status "applied": stored and the item's last inspection updated.
 * 201 status "stored_not_applied": stored, but it arrived after a newer inspection (out of order).
 * 200 status "duplicate": this messageId was already received; nothing changed. Safe to retry.
 * 400 bad input, 403 missing permission, 404 unknown asset tag.
 * Meant for an integration user with only the CareLoop Integration permission set.
 */
@RestResource(urlMapping='/careloop/v1/inspections')
global with sharing class InspectionRestResource {
  @HttpPost
  global static void receive() {
    RestResponse res = RestContext.response;
    res.addHeader('Content-Type', 'application/json');
    InspectionService.Outcome outcome;
    InspectionService.Message message;
    try {
      message = (InspectionService.Message) JSON.deserialize(
        RestContext.request.requestBody.toString(),
        InspectionService.Message.class
      );
    } catch (Exception e) {
      outcome = new InspectionService.Outcome();
      outcome.errorCode = 'BAD_REQUEST';
      outcome.message = 'Send one JSON object with messageId, assetTag, inspectedAt (ISO 8601 with a time zone) and result.';
    }
    if (outcome == null) {
      outcome = InspectionService.receive(
        new List<InspectionService.Message>{ message }
      )[0];
    }
    res.statusCode = statusFor(outcome);
    res.responseBody = Blob.valueOf(JSON.serialize(outcome, true));
  }

  @TestVisible
  static Integer statusFor(InspectionService.Outcome o) {
    if (o.success) {
      return o.status == InspectionService.DUPLICATE ? 200 : 201;
    }
    if (o.errorCode == InspectionService.NO_ACCESS) {
      return 403;
    }
    if (o.errorCode == InspectionService.ITEM_NOT_FOUND) {
      return 404;
    }
    return 400;
  }
}
