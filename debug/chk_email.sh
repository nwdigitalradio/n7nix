#!/bin/bash
#
# Verify email configuration for email using postfix
#
# DEBUG=1

scriptname="`basename $0`"
USER=$(whoami)

REALNAME="ANONYMOUS"
my_email_addr="basil@pacabunga.com"

sendto_remote="$my_email_addr"
sendto_local="$USER@localhost"
ccto=
SPOOL_FILE="/var/mail/$USER"

GROUP="mail"

TMPDIR=/home/$USER/tmp
INDEX_FILENAME="$TMPDIR/indexfile.txt"
MSG_FILENAME="$TMPDIR/testmsg.txt"

MUTT="/usr/bin/mutt"
# Set boolean for this script generated email body
bgenbody="false"
outboxfile_cnt=0

function dbgecho { if [ ! -z "$DEBUG" ] ; then echo "$*"; fi }

# ===== function send_email
# Needs argument for who to send to
function send_email() {

    sendto="$1"

    {
    # if index file doesn't exist create it & set contents to a zero
    if [ ! -e "$INDEX_FILENAME" ] ; then
        echo "INFO: file $INDEX_FILENAME DOES NOT exist"
        echo "0" > $INDEX_FILENAME
    fi

    # Load the test index
    testindex=$(cat $INDEX_FILENAME)

    # Look for a file to make email body
    #   - if it doesn't exist make something up
    if [ ! -e "$MSG_FILENAME" ] ;then
    {
        echo "Sent on: $(date "+%m/%d %T %Z")"
        echo "/$(whoami)"
        bgenbody="true"
    } > $MSG_FILENAME
    fi

    # get the test file size
    FILESIZE=$(stat -c%s "$MSG_FILENAME")
    echo "Test $(date "+%m/%d/%y") #$testindex, File size of $MSG_FILENAME = $FILESIZE"

    subject="test email $(hostname) $(date "+%m/%d/%y"), size: $FILESIZE, #$testindex"

    echo "$subject"

    # Test if Cc: is used
    if [[ -z "$ccto" ]] ; then
        $MUTT -s "$subject" $sendto < $MSG_FILENAME
    else
        $MUTT -s "$subject" -c $ccto $sendto < $MSG_FILENAME
    fi

    # increment the index
    let testindex=$testindex+1

    # Write new index back out to index file
    echo "$testindex" > $INDEX_FILENAME

    # If this script generated the mail body delete the temporary file.
    if  [ "$bgenbody" = "true" ] ; then
        rm "$MSG_FILENAME"
    fi
    echo "email generation for $sendto finished."
    } >> $email_logfile
}

# ===== function get_last_maillog
#
# May have to use:
#        journalctl SYSLOG_FACILITY=2
# instead of:
#       /var/log/mail.log

get_last_maillog() {
   filename="/var/log/mail.log"
   last_ml=$(tail -n1 $filename)
   last_ln=$(wc -l $filename | cut -d ' ' -f1)
   echo "last line mail log[$last_ln]: $last_ml" >> $email_logfile
}

# ===== function get_mail_log
dump_maillog() {
   filename="/var/log/mail.log"
   {
   filesize=$(stat --printf="%s" $filename)
   if (( filesize == 0 )) ; then
      echo "No entries in $filename trying $filename.1"
      filename=$(echo "$filename.1")
      filesize=$(stat --printf="%s" $filename)
   fi

   echo "dump_maillog: size of file: $filename: $filesize"
   echo "debug: using start line: $last_ml"
   echo "debug: using from line number: $last_ln to last line: $(wc -l $filename | cut -d ' ' -f1)"

   echo "mail.log start"

   # wait for log file to populate
   sleep 2
   sed -n $last_ln,\$p  $filename

   echo "mail.log end"
   echo
   } >> $email_logfile
}

# ===== function dump_files
dump_files() {

filelist="/etc/hostname /etc/hosts /etc/postfix/main.cf /var/mail/$USER"
{
   for fname in `echo ${filelist}` ; do

      if [ -e "$fname" ] ; then
         echo "==== file: $fname"
         cat $fname
         echo
      else
         echo "file: $fname does not exist"
      fi
   done
} >> $email_logfile
}

# ===== function chk_spool_file
chk_spool_file() {
{
   if [ ! -e "$SPOOL_FILE" ] ; then
      echo "Spool file $SPOOL_FILE" does not exist!
      sudo touch $SPOOL_FILE
      sudo chown $USER:mail $SPOOL_FILE
   else
      echo "Spool file $SPOOL_FILE  does exist"
   fi
   ls -al /var/mail
} >> $email_logfile
}

# ===== function get_realname

function get_realname() {
# Check if REALNAME variable has been manually set in this script
if [ "$REALNAME" = "ANONYMOUS" ] ; then
    echo -n "Enter your real name ie. Joe Blow, followed by [enter]"
    # -p display PROMPT without a trailing new line
    # -e readline is used to obtain the line
    read -ep ": " REALNAME
fi
}

# ===== function config_mutt
config_mutt() {

muttcfg_file="/home/$USER/.muttrc"

# Set directory where mail will stored
#  Must match folder & spoolfile directories in .muttrc file below

MAILDIR="/home/$USER/Mail"
if [ ! -d $MAILDIR ] ; then
   # Setup up mutt Maildir
   mkdir -p $MAILDIR/{,cur,tmp,new}
   mkdir -p $MAILDIR/inbox/{,cur,tmp,new}
   mkdir -p $MAILDIR/sent/{,cur,tmp,new}
   mkdir -p $MAILDIR/drafts/{,cur,tmp,new}
   mkdir -p $MAILDIR/trash/{,cur,tmp,new}
   mkdir -p $MAILDIR/attachments/{,cur,tmp,new}
   chown -R $USER:$USER $MAILDIR
fi

# Check if .muttrc file exists
if [ ! -f "$muttcfg_file" ] ; then
   get_realname

   # Create a .muttrc heredoc without parameter expansion
   echo "Creating a new .muttrc file" >> $email_logfile
   cat << 'EOT' > $muttcfg_file
set editor="nano"			# light weight emacs type editor
set hostname="pacabunga.com"
set alias_file=~/.mutt/aliases	# if you have an aliases file:
#source $alias_file		# load aliases

# Mail store stuff

set check_mbox_size=yes
set folder = $HOME/Mail     # All filenames reference from this
#set spoolfile=$HOME/Mail
mailboxes +inbox               # where to find new messages
set mbox_type=maildir          # the format e-mail is stored in
set edit_headers=yes
set autoedit = yes

set mbox=+inbox                # save incoming e-mail to inbox
set record=+sent               # save outgoing e-mail to sent
set postponed=+postponed
set move=ask-yes

set signature="$HOME/.signature.short"
set confirmappend = no
set smart_wrap = yes

folder-hook ipfilter set sort=threads
folder-hook . set sort=date-sent

# keybindings
# rebind delete to move the e-mail to the trash
macro index,pager   d "s+trash\n"  "Save the message to +trash"
bind index,pager    G imap-fetch-mail

# Headers to ignore
ignore *
unignore from date subject to cc bcc
unignore organization organisation
unignore posted-to: reply-to:
hdr_order date from to cc subject

set sendmail_wait =-1   	# don't wait to send an  e-mail
#  the -oem flag to cause errors to be mailed back;
#  the -oi flag to ignore dots in incoming messages
set sendmail="/usr/sbin/sendmail -oi -oem" # used on linux machine

set user_agent=no		# Don't set a "User-Agent" in header
set use_from=yes
EOT

   # Last 3 lines in .muttrc require parameter expansion

{
#   echo "set spoolfile=/var/mail/$USER"
   echo "set from=$my_email_addr    # set default 'from:' address"
   echo "set realname=\"$REALNAME\""
   echo "my_hdr Reply-To: $my_email_addr"
} >> $muttcfg_file

else

    echo ".muttrc file already exists" >> $email_logfile
    realname=$(grep -i "set realname" $muttcfg_file | cut -d '=' -f2)

    if [ -z "$realname" ] ; then
        echo "No real name found"
        get_realname
    else
        REALNAME=$realname
    fi
    echo "Using Real Name: $REALNAME"
fi

chown $USER:$USER $muttcfg_file
}

# ===== main

# Running as root?
if [[ $EUID == 0 ]] ; then
   echo
   echo "You are running this script as root ... don't do that."
   exit 1
fi

# Setup tmp directory
if [ ! -d "$TMPDIR" ] ; then
  mkdir "$TMPDIR"
fi

# Remove any old message files
if [ -e "$MSG_FILENAME" ] ; then
   rm $MSG_FILENAME
fi

# Create log file name
email_logfile="$TMPDIR/elog_$USER.txt"

echo "$scriptname started: $(date)" | tee $email_logfile
echo | tee -a $email_logfile

# has the mutt email program been installed
type -P $MUTT &>/dev/null
if [ $? -ne 0 ] ; then
   pkg_name="mutt"
   # Get here if mutt program NOT installed.
   echo "$scriptname: mutt not installed."
   # Test if mutt package has already been installed.
   is_pkg_installed $pkg_name
   if [ $? -ne 0 ] ; then
      echo "$scriptname: Will Install $pkg_name package"
      apt-get install -y -q $pkg_name
   fi
fi

#default sendto address
sendto_addr="$sendto_local"

# if there are any args then parse them
while [[ $# -gt 0 ]] ; do
   key="$1"

   case $key in
      -d|--debug)
        DEBUG=1
        echo "Set debug flag"
        ;;
      -l|--local)
        sendto_addr="$sendto_local"
        ;;
      -r|--remote)
        sendto_addr="$sendto_remote"
        ;;
      *)
	echo "Unknown command line option: $key"
	usaged
	exit 1
	;;
   esac
shift # past argument or value
done

echo " ==== send email to: $sendto_addr"  >> $email_logfile
send_email $sendto_addr
chk_spool_file
config_mutt
get_last_maillog


echo " ==== dump_maillog"  >> $email_logfile
dump_maillog
dump_files

echo | tee -a $email_logfile
echo "$scriptname finished: $(date)" | tee -a $email_logfile

exit 0
