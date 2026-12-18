/**
 * Apex for the recallReview Lightning web component used by safety reviewers.
 */
public with sharing class RecallReviewController {
  public class MatchRow {
    @AuraEnabled
    public Id id;
    @AuraEnabled
    public String name;
    @AuraEnabled
    public Decimal score;
    @AuraEnabled
    public String reason;
    @AuraEnabled
    public String nid;
    @AuraEnabled
    public String title;
    @AuraEnabled
    public String product;
    @AuraEnabled
    public String issue;
    @AuraEnabled
    public String recallClass;
    @AuraEnabled
    public String officialUrl;
    @AuraEnabled
    public Date lastUpdated;
    @AuraEnabled
    public String modelName;
    @AuraEnabled
    public String manufacturer;
    @AuraEnabled
    public Integer itemsAffected;
  }

  public class ConfirmResult {
    @AuraEnabled
    public Integer itemsHeld;
    @AuraEnabled
    public Integer reservationsCancelled;
    @AuraEnabled
    public Integer tasksCreated;
  }

  @AuraEnabled
  public static List<MatchRow> getPendingMatches() {
    try {
      List<Recall_Match__c> matches = [
        SELECT
          Id,
          Name,
          Match_Score__c,
          Match_Reason__c,
          Equipment_Model__c,
          Equipment_Model__r.Name,
          Equipment_Model__r.Manufacturer__c,
          Recall_Notice__r.NID__c,
          Recall_Notice__r.Title__c,
          Recall_Notice__r.Product__c,
          Recall_Notice__r.Issue__c,
          Recall_Notice__r.Recall_Class__c,
          Recall_Notice__r.Source_URL__c,
          Recall_Notice__r.Last_Updated__c
        FROM Recall_Match__c
        WHERE Review_Status__c = 'Pending Review'
        WITH USER_MODE
        ORDER BY Match_Score__c DESC, Name
        LIMIT 100
      ];
      Set<Id> modelIds = new Set<Id>();
      for (Recall_Match__c m : matches) {
        modelIds.add(m.Equipment_Model__c);
      }
      Map<Id, Integer> counts = new Map<Id, Integer>();
      for (AggregateResult ar : [
        SELECT Equipment_Model__c modelId, COUNT(Id) n
        FROM Equipment_Item__c
        WHERE
          Equipment_Model__c IN :modelIds
          AND Status__c NOT IN ('Retired', 'Safety Hold')
        WITH USER_MODE
        GROUP BY Equipment_Model__c
      ]) {
        counts.put((Id) ar.get('modelId'), (Integer) ar.get('n'));
      }
      List<MatchRow> rows = new List<MatchRow>();
      for (Recall_Match__c m : matches) {
        rows.add(toRow(m, counts));
      }
      return rows;
    } catch (QueryException e) {
      throw auraError(
        'You do not have access to recall matches. Ask an admin for the CareLoop Safety Reviewer permission set.'
      );
    }
  }

  @AuraEnabled
  public static ConfirmResult confirmMatch(
    Id matchId,
    String notes,
    Boolean checkedOfficialNotice
  ) {
    try {
      SafetyHoldService.Outcome o = SafetyHoldService.confirm(
        matchId,
        notes,
        checkedOfficialNotice
      );
      ConfirmResult r = new ConfirmResult();
      r.itemsHeld = o.itemsHeld;
      r.reservationsCancelled = o.reservationsCancelled;
      r.tasksCreated = o.tasksCreated;
      return r;
    } catch (SafetyHoldService.ReviewException e) {
      throw auraError(e.getMessage());
    } catch (DmlException e) {
      throw auraError('Could not save the decision: ' + e.getDmlMessage(0));
    }
  }

  @AuraEnabled
  public static void rejectMatch(Id matchId, String notes) {
    try {
      SafetyHoldService.reject(matchId, notes);
    } catch (SafetyHoldService.ReviewException e) {
      throw auraError(e.getMessage());
    } catch (DmlException e) {
      throw auraError('Could not save the decision: ' + e.getDmlMessage(0));
    }
  }

  private static MatchRow toRow(Recall_Match__c m, Map<Id, Integer> counts) {
    MatchRow r = new MatchRow();
    r.id = m.Id;
    r.name = m.Name;
    r.score = m.Match_Score__c;
    r.reason = m.Match_Reason__c;
    r.nid = m.Recall_Notice__r.NID__c;
    r.title = m.Recall_Notice__r.Title__c;
    r.product = m.Recall_Notice__r.Product__c;
    r.issue = m.Recall_Notice__r.Issue__c;
    r.recallClass = m.Recall_Notice__r.Recall_Class__c;
    String url = m.Recall_Notice__r.Source_URL__c;
    r.officialUrl = (url != null &&
      url.startsWithIgnoreCase(RecallImportService.OFFICIAL_PREFIX))
      ? url
      : null;
    r.lastUpdated = m.Recall_Notice__r.Last_Updated__c;
    r.modelName = m.Equipment_Model__r.Name;
    r.manufacturer = m.Equipment_Model__r.Manufacturer__c;
    r.itemsAffected = counts.containsKey(m.Equipment_Model__c)
      ? counts.get(m.Equipment_Model__c)
      : 0;
    return r;
  }

  private static AuraHandledException auraError(String message) {
    AuraHandledException e = new AuraHandledException(message);
    e.setMessage(message);
    return e;
  }
}
