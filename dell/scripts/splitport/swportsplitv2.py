import argparse
import subprocess
import textwrap
import os
import sys

version = '1.1'

def log(message):
	print(message)

def query_yes_no(question = "Are you sure?", default="no"):
    valid = {"yes": True, "y": True, "ye": True,
             "no": False, "n": False}
    if default is None:
        prompt = " [y/n] "
    elif default == "yes":
        prompt = " [Y/n] "
    elif default == "no":
        prompt = " [y/N] "
    else:
        raise ValueError("Invalid default answer: '%s'" % default)

    while True:
        sys.stdout.write(question + prompt)
        if sys.version_info[0] == 2:
        	choice = raw_input().lower()
        elif sys.version_info[0] >= 3:
        	choice = input().lower()

        if default is not None and choice == '':
            return valid[default]
        elif choice in valid:
            return valid[choice]
        else:
            sys.stdout.write("Please respond with 'yes' or 'no' "
                             "(or 'y' or 'n').\n")

def show_error_msg(message):
	log("Error: " + message)

###########################################################
#        Get Status Ouptut
# (replacement old the depreciated call st, res = get_status_output("..")

def standarize_str(tmp):
    ''' if python version major is 3, then tmp is unicode (utf-8) byte string
        and need to be converted to regular string
    '''
    if sys.version_info[0] == 2:
        return tmp.strip()
    elif sys.version_info[0] == 3:
        return tmp.decode("utf-8", 'ignore').strip()
    else:
        return tmp.decode("utf-8", 'ignore').strip()

"""
if sys.version_info[0] == 3:
    p = subprocess.Popen([command], shell=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    stdout, stderr = p.communicate(timeout=time)
    responseMessage = standarize_str(stdout)
    log(responseMessage)
    return p.returncode, responseMessage
else:
    p = subprocess.Popen([command], shell=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    stdout, stderr = p.communicate()
    responseMessage = standarize_str(stdout)
    log(responseMessage)
    return p.returncode, responseMessage
"""
def get_status_output(command, time=10):
    try:
    	log("--------------------------------------------")
    	log("Command: " + command)
    	log("--------------------------------------------")
    	status = subprocess.call(command, time, shell=True)
    	return status
    except:
        log("\nError while reading output from command - " + command + "\n")
        return 1

query_device_command = "mlxconfig -d {0} query"
set_split_mode_command = "yes | mlxconfig -d {0} set SPLIT_MODE={1}"
swreset_command = "flint -d {0} swreset"
split_por_32_1 = "yes | mlxconfig -d {0} set SPLIT_PORT_32_1[{1}]={2}"
split_port_64_33 = "yes | mlxconfig -d {0} set SPLIT_PORT_64_33[{1}]={2}"
ports_status_command = "mlxconfig -d {} q {}"
summary = {}
port_log_message = "Processing port {0}:"
device_name_log_message = "Processing device {0}"

def rebootDevice(device):
	get_status_output(swreset_command.format(device))

def splitPorts(devices, ports, splitMode, reboot=False):
	global summary
	summary = {}
	for device in devices:
		summary[device] = {"success": [], "failed": []}
		countOfSplittedPorts = 0
		log(device_name_log_message.format(device))
		log('-------------------------------------------')
		for port in ports:
			log(port_log_message.format(port))
			if port < 33:
				split_port_command = (split_por_32_1).format(device, (port - 1), splitMode)
			else:
				split_port_command = (split_port_64_33).format(device, (port - 33), splitMode)

			#execute commands set
			status = get_status_output(split_port_command)
			if status == 0:
				countOfSplittedPorts = countOfSplittedPorts + 1
				summary[device]['success'].append(port)
			else:
				summary[device]['failed'].append(port)

		if countOfSplittedPorts > 0 and reboot:
			rebootDevice(device)

		log("------------------- End -------------------\n")

	log("------------------- SUMMARY -------------------\n")
	for device in summary:
		log("Device: " + device)
		deviceInfo = summary[device]
		for key in deviceInfo:
			log("\t- " + key + " Ports")
			log("\t {}".format(deviceInfo[key]))
		log("-----------------------------------")

	if reboot:
		log("Note, updated switch(es) are rebooting!\n")

def split(args):
	question = 'Are you sure you want to Split provided ports?'
	if args.reboot:
		question = question + '\nThis command will reboot the switch(es)'
	if (args.start is not None and args.end is not None and args.port is not None):
		show_error_msg('either [-s and -e] OR [-p] options should be provided, not both')

	elif (args.start is not None and args.end is None):
		show_error_msg('-e|--end option is missing')

	elif (args.end is not None and args.start is None):
		show_error_msg('-s|--start option is missing')

	elif (args.start is not None and args.end is not None):
		ports = range(args.start, (args.end + 1))
		if query_yes_no(question=question):
			splitPorts(args.device, ports, 1, args.reboot)

	elif args.port is not None:
		if query_yes_no(question=question):
			splitPorts(args.device, args.port, 1, args.reboot)

	else:
		show_error_msg('please provide port, list of ports OR range of ports to be splitted')

def unsplit(args):
	question = 'Are you sure you want to Unsplit provided ports?'
	if args.reboot:
		question = question + '\nThis command will reboot the switch(es)'
	if (args.start is not None and args.end is not None and args.port is not None):
		show_error_msg('either [-s and -e] OR [-p] options should be provided, not both')

	elif (args.start is not None and args.end is None):
		show_error_msg('-e|--end option is missing')

	elif (args.end is not None and args.start is None):
		show_error_msg('-s|--start option is missing')

	elif (args.start is not None and args.end is not None):
		ports = range(args.start, (args.end + 1))
		if query_yes_no(question=question):
			splitPorts(args.device, ports, 0, args.reboot)

	elif args.port is not None:
		if query_yes_no(question=question):
			splitPorts(args.device, args.port, 0, args.reboot)

	else:
		show_error_msg('please provide port, list of ports OR range of ports to be unsplitted')

def enableDisableSplit(args):
	global summary
	summary = {"success": [], "failed": []}
	mode = "enable split"
	splitValue = 1
	if args.command == 'disable_split':
		mode = "disable split"
		splitValue = 0
	question = 'Are you sure you want to {} mode?'
	if args.reboot:
		question = question + '\nThis command will reboot the switch(es)'
	if query_yes_no(question=question.format(mode)):
		for device in args.device:
			log(device_name_log_message.format(device))
			log('-------------------------------------------')

			status = get_status_output(set_split_mode_command.format(device, splitValue))
			if status == 0:
				if args.reboot:
					rebootDevice(device)
				summary['success'].append(device)
			else:
				summary['failed'].append(device)

			log("------------------- End -------------------\n")
		log("------------------- SUMMARY -------------------\n")
		for key in summary:
			log("\t" + key + " devices: ")
			log("\t {}".format( summary[key]))
		log("------------------------------------------------")
		if args.reboot:
			log("Note, updated switch(es) are rebooting!\n")

def portsStatus(args):
	portsString = ''
	for port in range(0, 64):
		if port > 31:
			portsString = portsString + ' SPLIT_PORT_64_33[{}]'.format((port - 32))
		else :
			portsString = portsString + ' SPLIT_PORT_32_1[{}]'.format(port)

	for device in args.device:
			log(device_name_log_message.format(device))
			log('-------------------------------------------')
			#log(ports_status_command.format(device, portsString))
			status = get_status_output(ports_status_command.format(device, portsString))
			log("------------------- End -------------------\n")

'''
Script main function, create parse, determine options and call required function
'''
def main():
	global argparse

	parser = argparse.ArgumentParser(prog='Switch port split',
			formatter_class=argparse.RawDescriptionHelpFormatter,
			usage=' %(prog)s version: ' + version + "\n\tThe swportsplit is a tool designed to split given port/range of ports capabilities.",
			epilog=textwrap.dedent('''\
COMMANDS:
-----------------
	enable_split        Enable Split on all switches in the list (default /tmp/splitsw.txt)
	disable_split       Disable Split on all switches in the list (default /tmp/splitsw.txt)
	split               Split on all switches in the list (default /tmp/splitsw.txt), Ports should be selected
	unsplit             Unsplit on all switches in the list (default /tmp/splitsw.txt), Ports should be selected
	status              Check port statuses for provided device(s)



Example of usage:
-----------------
	Enable Split: python swportsplit.py enable_split
	Disable Split: python swportsplit.py disable_split -f /tmp/splitsw.txt
	Split Single Port: python swportsplit.py split -d lid-5 lid-4 -p 1
	Unsplit Range of Ports: python swportsplit.py unsplit -f /tmp/splitsw.txt -s 1 -e 10
	Status: python swportsplit.py status -d lid-4

				''')
			)

	parser.add_argument("-v", "--version",
		help="Show the tool's version information and exit.",
		action='store_true')

	parser.add_argument('command', help='Command to be executed')

	rangePorts = parser.add_argument_group('OPTIONS')
	rangePorts.add_argument('-f', '--file',
		help='Perform operation for a specified list of MST device listed in file path, default: /tmp/splitsw.txt',
		metavar="/tmp/splitsw.txt", default='/tmp/splitsw.txt')
	rangePorts.add_argument('-d', '--device',
		help='Perform operation for a specified MST device(s)',
		metavar="<lid-5>", nargs="+")
	rangePorts.add_argument('-p', '--port', required=False, type=int,
		help='Port(s) to make split on', metavar="1",
		choices=range(1, 65), nargs="+")
	rangePorts.add_argument('-s', '--start', type=int,
		help='Start splitting port number, required when end port (-e) option provided', metavar="<port_number>",
		choices=range(1, 65))
	rangePorts.add_argument('-e', '--end', type=int,
		help='End splitting port number, required when start port (-s) option provided', metavar="<port_number>",
		choices=range(1, 65))
	rangePorts.add_argument('--reboot', action='store_true',
		help='Reboot devices after configuration')

	args = parser.parse_args()

	if args.version:
		log('swportsplit version: ' + version)
	else:
		commandsSwitcher = {
			'enable_split': enableDisableSplit,
			'disable_split': enableDisableSplit,
			'split': split,
			'unsplit': unsplit,
			'status': portsStatus
		}

		func = commandsSwitcher.get(args.command, False)
		if func:
			if args.device is None:
				args.device = list()
				if not os.path.exists(args.file):
					show_error_msg('File not exist: ' + args.file)
				else:
					file = open(args.file)
					args.device = file.read().splitlines()
					func(args)
			else:
				func(args)
		else:
			show_error_msg('Invalid Command')


if __name__ == '__main__':
	main()
