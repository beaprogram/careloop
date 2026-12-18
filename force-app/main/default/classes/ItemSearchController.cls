/**
 * Apex for the itemSearch Lightning web component. Thin layer over the selector and
 * ReservationService. Errors are returned as AuraHandledException with a safe message.
 */
public with sharing class ItemSearchController {
  public class ItemRow {
    @AuraEnabled
    public Id id;
    @AuraEnabled
    public String assetTag;
    @AuraEnabled
    public String modelName;
    @AuraEnabled
    public String category;
    @AuraEnabled
    public String serialNumber;
    @AuraEnabled
    public String status;
  }

  @AuraEnabled(cacheable=true)
  public static List<String> getCategories() {
    List<String> values = new List<String>();
    for (
      Schema.PicklistEntry e : Equipment_Model__c.Category__c.getDescribe()
        .getPicklistValues()
    ) {
      if (e.isActive()) {
        values.add(e.getValue());
      }
    }
    return values;
  }

  @AuraEnabled
  public static List<ItemRow> searchItems(String term, String category) {
    try {
      List<ItemRow> rows = new List<ItemRow>();
      for (
        Equipment_Item__c i : EquipmentItemSelector.search(
          term,
          category,
          'Available',
          50
        )
      ) {
        ItemRow r = new ItemRow();
        r.id = i.Id;
        r.assetTag = i.Asset_Tag__c;
        r.modelName = i.Equipment_Model__r.Name;
        r.category = i.Equipment_Model__r.Category__c;
        r.serialNumber = i.Serial_Number__c;
        r.status = i.Status__c;
        rows.add(r);
      }
      return rows;
    } catch (QueryException e) {
      throw newAuraError(
        'You do not have access to equipment items. Ask an admin for the CareLoop Staff permission set.'
      );
    }
  }

  @AuraEnabled
  public static Id reserveItem(Id itemId, Id borrowerId, Date dueDate) {
    ReservationService.Result r = ReservationService.reserve(
      new List<ReservationService.Request>{
        new ReservationService.Request(
          itemId,
          borrowerId,
          dueDate,
          'Lightning Console'
        )
      }
    )[0];
    if (!r.success) {
      throw newAuraError(r.message);
    }
    return r.loanId;
  }

  private static AuraHandledException newAuraError(String message) {
    AuraHandledException e = new AuraHandledException(message);
    e.setMessage(message);
    return e;
  }
}
