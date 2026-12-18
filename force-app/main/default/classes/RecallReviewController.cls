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

  public class SerialHit {
    @AuraEnabled
    public String serial;
    @AuraEnabled
    public Boolean found;
    @AuraEnabled
    public Id itemId;
    @AuraEnabled
    public String assetTag;
    @AuraEnabled
    public String status;
    @AuraEnabled
    public String modelName;
  }

  public static final Integer MAX_SERIALS = 50;

  /**
   * Checks serial numbers copied from an official notice against the fleet. Separators: commas,
   * semicolons, spaces or new lines. At most 50 per check. Read only: it never changes an item.
   */
  @AuraEnabled
  public static List<SerialHit> checkSerialNumbers(String serialText) {
    List<String> serials = new List<String>();
    for (
      String raw : (serialText == null ? '' : serialText).split('[,;\\s]+')
    ) {
      String s = raw.trim();
      if (s.length() > 0 && s.length() <= 40 && !serials.contains(s)) {
        serials.add(s);
      }
    }
    if (serials.size() > MAX_SERIALS) {
      throw auraError(
        'Check at most ' + MAX_SERIALS + ' serial numbers at a time.'
      );
    }
    Map<String, List<Equipment_Item__c>> bySerial = new Map<String, List<Equipment_Item__c>>();
    try {
      for (
        Equipment_Item__c item : EquipmentItemSelector.bySerialNumbers(
          new Set<String>(serials)
        )
      ) {
        String key = item.Serial_Number__c.toUpperCase();
        if (!bySerial.containsKey(key)) {
          bySerial.put(key, new List<Equipment_Item__c>());
        }
        bySerial.get(key).add(item);
      }
    } catch (QueryException e) {
      throw auraError(
        'You do not have access to equipment items. Ask an admin for the CareLoop Staff permission set.'
      );
    }
    List<SerialHit> hits = new List<SerialHit>();
    for (String serial : serials) {
      List<Equipment_Item__c> items = bySerial.get(serial.toUpperCase());
      if (items == null) {
        SerialHit miss = new SerialHit();
        miss.serial = serial;
        miss.found = false;
        hits.add(miss);
        continue;
      }
      for (Equipment_Item__c item : items) {
        SerialHit h = new SerialHit();
        h.serial = serial;
        h.found = true;
        h.itemId = item.Id;
        h.assetTag = item.Asset_Tag__c;
        h.status = item.Status__c;
        h.modelName = item.Equipment_Model__r.Name;
        hits.add(h);
      }
    }
    return hits;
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
