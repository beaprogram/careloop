/**
 * Flow action wrapper around ReservationService.
 */
public with sharing class ReservationInvocable {
  public class Input {
    @InvocableVariable(label='Item Id' required=true)
    public Id itemId;
    @InvocableVariable(label='Borrower Contact Id' required=true)
    public Id borrowerId;
    @InvocableVariable(label='Due Date')
    public Date dueDate;
    @InvocableVariable(label='Channel')
    public String channel;
  }

  public class Output {
    @InvocableVariable(label='Success')
    public Boolean success;
    @InvocableVariable(label='Loan Id')
    public Id loanId;
    @InvocableVariable(label='Error Code')
    public String errorCode;
    @InvocableVariable(label='Message')
    public String message;
  }

  @InvocableMethod(
    label='Reserve Equipment Item'
    description='Locks the item, rechecks it is Available and creates a Reserved loan.'
    category='CareLoop'
  )
  public static List<Output> reserve(List<Input> inputs) {
    List<ReservationService.Request> requests = new List<ReservationService.Request>();
    for (Input i : inputs) {
      requests.add(
        new ReservationService.Request(
          i.itemId,
          i.borrowerId,
          i.dueDate,
          String.isBlank(i.channel) ? 'Intake Flow' : i.channel
        )
      );
    }
    List<Output> outputs = new List<Output>();
    for (ReservationService.Result r : ReservationService.reserve(requests)) {
      Output o = new Output();
      o.success = r.success;
      o.loanId = r.loanId;
      o.errorCode = r.errorCode;
      o.message = r.message;
      outputs.add(o);
    }
    return outputs;
  }
}
