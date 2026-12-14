typedef Fields = Map<String, dynamic>;

class Milestone {
  const Milestone(this.id, this.label, this.weight, [this.completed]);
  final String id, label;
  final int weight;
  final String? completed;
}

class Goal {
  const Goal(this.id, this.title, this.steps, {this.due, this.archived=false, this.version=0});
  final String id,title;
  final String? due;
  final bool archived;
  final int version;
  final List<Milestone> steps;
  int get total => steps.fold(0,(n,s)=>n+s.weight);
  int get earned => steps.fold(0,(n,s)=>n+(s.completed==null?0:s.weight));
  double? get progress => total==0 ? null : earned/total;
  Goal edit({String? name,List<Milestone>? milestones,bool? archive}) =>
    Goal(id,name??title,milestones??steps,due:due,archived:archive??archived,version:version);
}

class Profile {
  const Profile({this.minutes,this.goal,this.version=0});
  final int? minutes;
  final String? goal;
  final int version;
}

class Catalog {
  const Catalog({this.goals=const {},this.profiles=const {}});
  final Map<String,Goal> goals;
  final Map<String,Profile> profiles;
  Profile profile(String key)=>profiles[key]??const Profile();
}

class Work {
  const Work(this.key,this.title,this.minutes,this.band,this.priority,this.finish,
      {this.deadline,this.linked=false,this.invitedOnly=false,this.stamp=''});
  final String key,title,stamp;
  final int? minutes;
  final int band,priority;
  final DateTime? deadline;
  final bool linked,invitedOnly;
  final Fields finish;
  String get id=>key.substring(key.indexOf('/')+1);
  bool get habit=>key.startsWith('habit/');
  String get reason=>[
    if(band<3) ['Overdue','Due today','Due tomorrow'][band],
    if(habit) 'Due habit' else ['Low priority','Medium priority','High priority'][priority],
    if(linked) 'Linked goal',
    minutes==null?'Needs estimate':'$minutes min',
  ].join(' · ');
  Work withMinutes(int? value)=>Work(key,title,value,band,priority,finish,
    deadline:deadline,linked:linked,invitedOnly:invitedOnly,stamp:stamp);
}

class Commitment {
  const Commitment(this.key,this.minutes,this.finish,this.outcome);
  final String key,outcome;
  final int minutes;
  final Fields finish;
  // Optional local clock metadata accompanies the immutable acceptance snapshot.
  int? get startMinute {
    final start=finish['startMinute'];
    return start is int && start>=0 && start+minutes<=1440?start:null;
  }
  bool get met=>outcome=='met'||outcome=='removed_met';
}

class PlanDay {
  const PlanDay({this.rev=0,this.capacity=90,this.reserve=9,this.original=const [],this.active=const []});
  final int rev,capacity,reserve;
  final List<Commitment> original,active;
  int get total=>original.fold(0,(n,i)=>n+i.minutes);
  int get earned=>original.fold(0,(n,i)=>n+(i.met?i.minutes:0));
  bool get uncertain=>original.any((i)=>i.outcome=='unknown');
  String get summary=>total==0?'No original plan':'${uncertain?"At least ":""}${(100*earned/total).round()}% · $earned of $total planned min';
}
